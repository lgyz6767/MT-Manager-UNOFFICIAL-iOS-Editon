//  MTAVTranscode.m
//  进程内转码 / 换封装：直接调 libav*（静态链接进扩展 dylib），不 spawn 任何可执行文件。
//  只用 LGPL 部分（未开启 --enable-gpl 的编解码器）。

#import <Foundation/Foundation.h>
#include <libavformat/avformat.h>
#include <libavcodec/avcodec.h>
#include <libavcodec/bsf.h>
#include <libavutil/opt.h>
#include <libavutil/imgutils.h>
#include <libavutil/channel_layout.h>
#include <libswscale/swscale.h>
#include <libswresample/swresample.h>

typedef void (^MTAVProgressBlock)(double p);

void MTAVLogf(NSString *fmt, ...);
static char gMTErr[256];
static void mt_seterr(const char *what, int code) {
    char buf[128] = {0};
    av_strerror(code, buf, sizeof(buf));
    snprintf(gMTErr, sizeof(gMTErr), "%s（%s %d）", what, buf, code);
}

static int mt_video_copyable(enum AVCodecID id) {
    switch (id) {
        case AV_CODEC_ID_H264:
        case AV_CODEC_ID_HEVC:
        case AV_CODEC_ID_MPEG4:
        case AV_CODEC_ID_MJPEG:
            return 1;
        default:
            return 0;
    }
}

static int mt_audio_copyable(enum AVCodecID id) {
    switch (id) {
        case AV_CODEC_ID_AAC:
        case AV_CODEC_ID_MP3:
        case AV_CODEC_ID_AC3:
        case AV_CODEC_ID_EAC3:
        case AV_CODEC_ID_ALAC:
            return 1;
        default:
            return 0;
    }
}

typedef struct {
    AVFormatContext *ic;
    AVFormatContext *oc;
    AVStream *vin, *ain, *vout, *aout;
    AVCodecContext *vdec, *venc, *adec, *aenc;
    struct SwsContext *sws;
    struct SwrContext *swr;
    AVFrame *frm, *vfrm, *afrm;
    AVPacket *pkt;
    AVBSFContext *vbsf;
    int64_t vframes, apts;
    BOOL vcopy, acopy;
} MTRW;

static void mt_close(MTRW *w) {
    if (w->sws) { sws_freeContext(w->sws); w->sws = NULL; }
    if (w->swr) swr_free(&w->swr);
    if (w->vdec) avcodec_free_context(&w->vdec);
    if (w->venc) avcodec_free_context(&w->venc);
    if (w->adec) avcodec_free_context(&w->adec);
    if (w->aenc) avcodec_free_context(&w->aenc);
    if (w->frm) av_frame_free(&w->frm);
    if (w->vfrm) av_frame_free(&w->vfrm);
    if (w->afrm) av_frame_free(&w->afrm);
    if (w->vbsf) av_bsf_free(&w->vbsf);
    if (w->pkt) av_packet_free(&w->pkt);
    if (w->oc) {
        if (w->oc->pb && !(w->oc->oformat->flags & AVFMT_NOFILE)) avio_closep(&w->oc->pb);
        avformat_free_context(w->oc);
        w->oc = NULL;
    }
    if (w->ic) avformat_close_input(&w->ic);
}

// 写入一包（把时间基从 srcTB 换到输出流自己的 time_base）
static int mt_write(MTRW *w, AVPacket *p, AVRational srcTB, AVStream *out) {
    p->stream_index = out->index;
    p->pts = av_rescale_q(p->pts, srcTB, out->time_base);
    if (p->dts != AV_NOPTS_VALUE) p->dts = av_rescale_q(p->dts, srcTB, out->time_base);
    if (p->duration > 0) p->duration = av_rescale_q(p->duration, srcTB, out->time_base);
    p->pos = -1;
    return av_interleaved_write_frame(w->oc, p);
}

static int mt_enc_video_frame(MTRW *w, AVFrame *f) {
    if (!w->sws) {
        w->sws = sws_getContext(f->width, f->height, (enum AVPixelFormat)f->format,
                                w->venc->width, w->venc->height, w->venc->pix_fmt,
                                SWS_BILINEAR, NULL, NULL, NULL);
        if (!w->sws) { mt_seterr("sws_getContext", 0); return -1; }
    }
    if (!w->vfrm) {
        w->vfrm = av_frame_alloc();
        w->vfrm->format = w->venc->pix_fmt;
        w->vfrm->width = w->venc->width;
        w->vfrm->height = w->venc->height;
        if (av_frame_get_buffer(w->vfrm, 32) < 0) return -1;
    }
    if (av_frame_make_writable(w->vfrm) < 0) { mt_seterr("av_frame_make_writable", 0); return -1; }
    sws_scale(w->sws, (const uint8_t * const *)f->data, f->linesize, 0, f->height,
              w->vfrm->data, w->vfrm->linesize);
    w->vfrm->pts = w->vframes++;
    int sr = avcodec_send_frame(w->venc, w->vfrm);
    if (sr < 0) { mt_seterr("avcodec_send_frame", sr); return -1; }
    AVPacket *op = av_packet_alloc();
    while (avcodec_receive_packet(w->venc, op) == 0) {
        mt_write(w, op, w->venc->time_base, w->vout);
        av_packet_unref(op);
    }
    av_packet_free(&op);
    return 0;
}

static int mt_enc_audio_frame(MTRW *w, AVFrame *af) {
    if (!w->swr) {
        AVChannelLayout st = AV_CHANNEL_LAYOUT_STEREO;
        if (swr_alloc_set_opts2(&w->swr, &st, w->aenc->sample_fmt, w->aenc->sample_rate,
                                &af->ch_layout, (enum AVSampleFormat)af->format, af->sample_rate,
                                0, NULL) < 0) return -1;
        if (swr_init(w->swr) < 0) return -1;
    }
    int outCount = (int)av_rescale_rnd(swr_get_delay(w->swr, af->sample_rate) + af->nb_samples,
                                       w->aenc->sample_rate, af->sample_rate, AV_ROUND_UP);
    if (outCount <= 0) return 0;
    if (!w->afrm) {
        w->afrm = av_frame_alloc();
        w->afrm->format = w->aenc->sample_fmt;
        w->afrm->sample_rate = w->aenc->sample_rate;
        av_channel_layout_default(&w->afrm->ch_layout, 2);
        w->afrm->nb_samples = outCount;
        if (av_frame_get_buffer(w->afrm, 0) < 0) return -1;
    } else if (w->afrm->nb_samples < outCount || av_frame_make_writable(w->afrm) < 0) {
        av_frame_unref(w->afrm);
        w->afrm->format = w->aenc->sample_fmt;
        w->afrm->sample_rate = w->aenc->sample_rate;
        av_channel_layout_default(&w->afrm->ch_layout, 2);
        w->afrm->nb_samples = outCount;
        if (av_frame_get_buffer(w->afrm, 0) < 0) return -1;
    }
    int got = swr_convert(w->swr, w->afrm->extended_data, outCount,
                          (const uint8_t **)af->extended_data, af->nb_samples);
    if (got <= 0) return 0;
    w->afrm->nb_samples = got;
    w->afrm->pts = w->apts;
    w->apts += got;
    if (avcodec_send_frame(w->aenc, w->afrm) < 0) return -1;
    AVPacket *op = av_packet_alloc();
    while (avcodec_receive_packet(w->aenc, op) == 0) {
        mt_write(w, op, w->aenc->time_base, w->aout);
        av_packet_unref(op);
    }
    av_packet_free(&op);
    return 0;
}

// 返回 nil 表示成功，否则为中文错误说明
// mode: 0 = 只换封装；1 = 硬件重编码；2 = 软件重编码；mode|=0x100 表示丢掉音频
NSString *MTAVConvertToMP4(NSString *inPath, NSString *outPath, int mode, MTAVProgressBlock prog) {
    static BOOL inited = NO;
    if (!inited) { av_log_set_level(AV_LOG_ERROR); inited = YES; }

    MTRW w; memset(&w, 0, sizeof(w));
    NSString *err = nil;
    int vs = -1, as = -1;
    BOOL useAudio = NO;
    const AVCodec *aencCodec = NULL, *adecCodec = NULL;

    if (avformat_open_input(&w.ic, inPath.UTF8String, NULL, NULL) < 0)
        return @"无法打开文件（容器不识别）";
    if (avformat_find_stream_info(w.ic, NULL) < 0) { err = @"读不出流信息"; goto done; }

    vs = av_find_best_stream(w.ic, AVMEDIA_TYPE_VIDEO, -1, -1, NULL, 0);
    as = av_find_best_stream(w.ic, AVMEDIA_TYPE_AUDIO, -1, -1, NULL, 0);
    if (vs < 0 && as < 0) { err = @"文件里没有音视频流"; goto done; }

    w.vcopy = (vs >= 0) && mt_video_copyable(w.ic->streams[vs]->codecpar->codec_id);
    if (vs >= 0 && !w.vcopy && mode == 0) {
        err = [NSString stringWithFormat:@"视频是 %s，MP4 装不下，需要重编码",
               avcodec_get_name(w.ic->streams[vs]->codecpar->codec_id)];
        goto done;
    }

    // 音频是否可用：能直接搬 或 能解+编码；都不行就只出视频
    if (as >= 0 && !(mode & 0x100)) {
        w.acopy = mt_audio_copyable(w.ic->streams[as]->codecpar->codec_id);
        if (w.acopy) {
            useAudio = YES;
        } else {
            adecCodec = avcodec_find_decoder(w.ic->streams[as]->codecpar->codec_id);
            aencCodec = avcodec_find_encoder_by_name("aac");
            if (!aencCodec) aencCodec = avcodec_find_encoder_by_name("aac_at");
            if (!aencCodec) aencCodec = avcodec_find_encoder(AV_CODEC_ID_AAC);
            useAudio = (adecCodec && aencCodec);
        }
    }

    if (avformat_alloc_output_context2(&w.oc, NULL, "mp4", outPath.UTF8String) < 0 || !w.oc) {
        err = @"创建输出上下文失败"; goto done;
    }

    // 视频
    if (vs >= 0) {
        w.vin = w.ic->streams[vs];
        w.vout = avformat_new_stream(w.oc, NULL);
        if (!w.vout || avcodec_parameters_copy(w.vout->codecpar, w.vin->codecpar) < 0) {
            err = @"创建视频输出流失败"; goto done;
        }
        w.vout->codecpar->codec_tag = 0;
        if (!w.vcopy) {
            const AVCodec *dcodec = avcodec_find_decoder(w.vin->codecpar->codec_id);
            if (!dcodec) {
                err = [NSString stringWithFormat:@"没有 %s 解码器",
                       avcodec_get_name(w.vin->codecpar->codec_id)];
                goto done;
            }
            w.vdec = avcodec_alloc_context3(dcodec);
            avcodec_parameters_to_context(w.vdec, w.vin->codecpar);
            w.vdec->pkt_timebase = w.vin->time_base;
            if (avcodec_open2(w.vdec, dcodec, NULL) < 0) { err = @"视频解码器打不开"; goto done; }

            const AVCodec *ecodec = nil;
            // 老式调色板/小尺寸素材：VideoToolbox 常直接拒帧，优先用软编
            BOOL palish = (w.vin->codecpar->format == AV_PIX_FMT_PAL8) ||
                          (w.vin->codecpar->codec_id == AV_CODEC_ID_MSRLE) ||
                          (w.vin->codecpar->codec_id == AV_CODEC_ID_MSVIDEO1) ||
                          (w.vin->codecpar->codec_id == AV_CODEC_ID_GIF);
            if (mode == 2 || palish) ecodec = avcodec_find_encoder(AV_CODEC_ID_MPEG4);
            if (!ecodec && mode == 1) ecodec = avcodec_find_encoder_by_name("h264_videotoolbox");
            if (!ecodec) ecodec = avcodec_find_encoder_by_name("h264_videotoolbox");
            if (!ecodec) ecodec = avcodec_find_encoder(AV_CODEC_ID_MPEG4);
            if (!ecodec) { err = @"设备上没有可用编码器"; goto done; }
            MTAVLogf(@"编码器：%s", ecodec->name);
            w.venc = avcodec_alloc_context3(ecodec);
            AVRational fr = av_guess_frame_rate(w.ic, w.vin, NULL);
            if (fr.num <= 0 || fr.den <= 0) fr = (AVRational){30, 1};
            w.venc->width = w.vin->codecpar->width & ~1;
            w.venc->height = w.vin->codecpar->height & ~1;
            if (w.venc->width <= 0 || w.venc->height <= 0) { err = @"视频分辨率异常"; goto done; }
            w.venc->pix_fmt = AV_PIX_FMT_YUV420P;
            if (ecodec->pix_fmts) {
                BOOL ok = NO;
                for (int i = 0; ecodec->pix_fmts[i] != AV_PIX_FMT_NONE; i++)
                    if (ecodec->pix_fmts[i] == AV_PIX_FMT_YUV420P) { ok = YES; break; }
                if (!ok) w.venc->pix_fmt = ecodec->pix_fmts[0];
            }
            // AVI 常见 time_base 是 1/1000000，MPEG-4 标准只允许 den <= 65535，
            // 直接沿用会被 avcodec_open2 以 EINVAL(-22) 拒掉，这里统一压成 1/fps。
            AVRational tb = av_inv_q(fr);
            if (tb.num <= 0 || tb.den <= 0 || tb.den > 60000) {
                int fps = (int)lrint(av_q2d(fr));
                if (fps < 1) fps = 25;
                if (fps > 60) fps = 60;
                tb = (AVRational){1, fps};
                fr = (AVRational){fps, 1};
            }
            w.venc->time_base = tb;
            w.venc->framerate = fr;
            w.venc->bit_rate = 6000000;
            w.venc->gop_size = 60;
            w.venc->max_b_frames = 0;
            av_opt_set(w.venc->priv_data, "realtime", "1", 0);
            av_opt_set(w.venc->priv_data, "allow_sw", "1", 0);
            int oerr = avcodec_open2(w.venc, ecodec, NULL);
            if (oerr < 0) {
                mt_seterr("avcodec_open2", oerr);
                err = [NSString stringWithFormat:@"编码器 %s 打不开，错误码 %d（%@）",
                       ecodec->name, oerr,
                       [NSString stringWithUTF8String:gMTErr] ?: @"未知"];
                goto done;
            }
            w.vout->time_base = w.venc->time_base;
            avcodec_parameters_from_context(w.vout->codecpar, w.venc);
        } else {
            w.vout->time_base = w.vin->time_base;
            // AVI 里的 MPEG-4 常见 packed B 帧，不拆包会时间戳错乱
            if (w.vin->codecpar->codec_id == AV_CODEC_ID_MPEG4) {
                const AVBitStreamFilter *f = av_bsf_get_by_name("mpeg4_unpack_bframes");
                if (f) {
                    AVBSFContext *b = NULL;
                    if (av_bsf_alloc(f, &b) == 0) {
                        avcodec_parameters_copy(b->par_in, w.vin->codecpar);
                        b->time_base_in = w.vin->time_base;
                        if (av_bsf_init(b) == 0) w.vbsf = b;
                        else av_bsf_free(&b);
                    }
                }
            }
        }
    }

    // 音频
    if (useAudio) {
        w.ain = w.ic->streams[as];
        w.aout = avformat_new_stream(w.oc, NULL);
        if (!w.aout) { err = @"创建音频输出流失败"; goto done; }
        if (w.acopy) {
            if (avcodec_parameters_copy(w.aout->codecpar, w.ain->codecpar) < 0) { err = @"复制音频参数失败"; goto done; }
            w.aout->codecpar->codec_tag = 0;
            w.aout->time_base = w.ain->time_base;
        } else {
            w.adec = avcodec_alloc_context3(adecCodec);
            avcodec_parameters_to_context(w.adec, w.ain->codecpar);
            w.adec->pkt_timebase = w.ain->time_base;
            if (avcodec_open2(w.adec, adecCodec, NULL) < 0) {
                avcodec_free_context(&w.adec);
                w.aout = NULL;
            } else {
                w.aenc = avcodec_alloc_context3(aencCodec);
                w.aenc->sample_rate = w.ain->codecpar->sample_rate ? w.ain->codecpar->sample_rate : 44100;
                av_channel_layout_default(&w.aenc->ch_layout, 2);
                w.aenc->sample_fmt = AV_SAMPLE_FMT_FLTP;
                w.aenc->bit_rate = 192000;
                w.aenc->time_base = (AVRational){1, w.aenc->sample_rate};
                if (avcodec_open2(w.aenc, aencCodec, NULL) < 0) {
                    avcodec_free_context(&w.aenc);
                    avcodec_free_context(&w.adec);
                    w.aout = NULL;
                } else {
                    w.aout->time_base = w.aenc->time_base;
                    avcodec_parameters_from_context(w.aout->codecpar, w.aenc);
                    if (w.aout->codecpar->extradata_size <= 0) {
                        // 没有 AudioSpecificConfig，mp4 muxer 一定写不出头，宁可只出视频
                        MTAVLogf(@"音频编码器 %s 没给 extradata，丢弃音轨", aencCodec->name);
                        avcodec_free_context(&w.aenc);
                        avcodec_free_context(&w.adec);
                        w.aout = NULL;
                    }
                }
            }
        }
    }

    if (!(w.oc->oformat->flags & AVFMT_NOFILE) &&
        avio_open(&w.oc->pb, outPath.UTF8String, AVIO_FLAG_WRITE) < 0) {
        err = @"输出文件写不了"; goto done;
    }
    AVDictionary *opts = NULL;
    av_dict_set(&opts, "movflags", "+faststart", 0);
    int herr = avformat_write_header(w.oc, &opts);
    av_dict_free(&opts);
    if (herr < 0) {
        mt_seterr("avformat_write_header", herr);
        MTAVLogf(@"写头失败：音轨=%d（%s）", w.aout != NULL,
                 w.aout ? avcodec_get_name(w.aout->codecpar->codec_id) : "无");
        if (w.aout && !(mode & 0x100)) {
            // 多半是音轨塞不进 mp4（标签/extradata），丢音轨再来一遍
            MTAVLogf(@"改为只出视频重试");
            mt_close(&w);
            return MTAVConvertToMP4(inPath, outPath, mode | 0x100, prog);
        }
        err = [NSString stringWithFormat:@"写 MP4 头失败，错误码 %d（%@）", herr,
               [NSString stringWithUTF8String:gMTErr] ?: @"未知"];
        goto done;
    }
    av_dict_free(&opts);

    w.pkt = av_packet_alloc();
    w.frm = av_frame_alloc();

    long long total = 0;
    @try {
        NSDictionary *a = [[NSFileManager defaultManager] attributesOfItemAtPath:inPath error:NULL];
        total = [a[NSFileSize] longLongValue];
    } @catch (__unused NSException *e) {}

    while (av_read_frame(w.ic, w.pkt) >= 0) {
        if (vs >= 0 && w.pkt->stream_index == vs) {
            if (w.vcopy) {
                if (w.vbsf) {
                    if (av_bsf_send_packet(w.vbsf, w.pkt) == 0) {
                        AVPacket *bp = av_packet_alloc();
                        while (av_bsf_receive_packet(w.vbsf, bp) == 0) {
                            mt_write(&w, bp, w.vin->time_base, w.vout);
                            av_packet_unref(bp);
                        }
                        av_packet_free(&bp);
                    } else {
                        mt_write(&w, w.pkt, w.vin->time_base, w.vout);
                    }
                } else {
                    mt_write(&w, w.pkt, w.vin->time_base, w.vout);
                }
            } else if (w.vdec) {
                if (avcodec_send_packet(w.vdec, w.pkt) >= 0) {
                    while (avcodec_receive_frame(w.vdec, w.frm) == 0) {
                        if (mt_enc_video_frame(&w, w.frm) < 0) {
                            err = [NSString stringWithFormat:@"编码视频帧失败（%@）",
                                   gMTErr[0] ? ([NSString stringWithUTF8String:gMTErr] ?: @"未知") : @"未知"];
                        }
                    }
                }
            }
        } else if (as >= 0 && w.pkt->stream_index == as && w.aout) {
            if (w.acopy) {
                mt_write(&w, w.pkt, w.ain->time_base, w.aout);
            } else if (w.adec) {
                if (avcodec_send_packet(w.adec, w.pkt) >= 0) {
                    while (avcodec_receive_frame(w.adec, w.frm) == 0)
                        mt_enc_audio_frame(&w, w.frm);
                }
            }
        }
        av_packet_unref(w.pkt);
        if (err) break;
        if (prog && total > 0) {
            static int tick = 0;
            if ((++tick & 15) == 0) {
                int64_t pos = avio_tell(w.ic->pb);
                if (pos > 0) prog((double)pos / (double)total);
            }
        }
    }

    if (!err) {
        // 冲干净解码器/编码器
        if (w.vbsf) {
            av_bsf_send_packet(w.vbsf, NULL);
            AVPacket *bp = av_packet_alloc();
            while (av_bsf_receive_packet(w.vbsf, bp) == 0) { mt_write(&w, bp, w.vin->time_base, w.vout); av_packet_unref(bp); }
            av_packet_free(&bp);
        }
        if (w.vdec) { avcodec_send_packet(w.vdec, NULL); while (avcodec_receive_frame(w.vdec, w.frm) == 0) mt_enc_video_frame(&w, w.frm); }
        if (w.adec) { avcodec_send_packet(w.adec, NULL); while (avcodec_receive_frame(w.adec, w.frm) == 0) mt_enc_audio_frame(&w, w.frm); }
        AVPacket *op = av_packet_alloc();
        if (w.venc) { avcodec_send_frame(w.venc, NULL); while (avcodec_receive_packet(w.venc, op) == 0) { mt_write(&w, op, w.venc->time_base, w.vout); av_packet_unref(op); } }
        if (w.aenc) { avcodec_send_frame(w.aenc, NULL); while (avcodec_receive_packet(w.aenc, op) == 0) { mt_write(&w, op, w.aenc->time_base, w.aout); av_packet_unref(op); } }
        av_packet_free(&op);
        if (av_write_trailer(w.oc) < 0) err = @"收尾写 MP4 失败";
    }

done:
    mt_close(&w);
    return err;
}
