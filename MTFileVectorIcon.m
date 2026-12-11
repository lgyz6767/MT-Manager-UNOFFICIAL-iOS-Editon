#import "MTFileVectorIcon.h"

static NSDictionary<NSString *, NSArray<NSString *> *> *MTIconData(void) {
    return @{
        @"folder": @[@"M10,4H4c-1.1,0 -1.99,0.9 -1.99,2L2,18c0,1.1 0.9,2 2,2h16c1.1,0 2,-0.9 2,-2V8c0,-1.1 -0.9,-2 -2,-2h-8l-2,-2"],
        @"text": @[@"M14,2L6,2c-1.1,0 -1.99,0.9 -1.99,2L4,20c0,1.1 0.89,2 1.99,2L18,22c1.1,0 2,-0.9 2,-2L20,8l-6,-6"],
        @"code": @[@"M14,2L6,2C4.9,2 4,2.9 4,4L4,20C4,21.1 4.9,22 6,22L18,22C19.1,22 20,21.1 20,20L20,8L14,2", @"M11.034,13.652L8.441,15.215L11.034,16.714L11.034,18.451L6.734,15.651L6.734,14.751L11.034,11.851L11.034,13.652", @"M17.207,15.562L13.007,18.449L12.995,16.712L15.464,15.164L13.007,13.65L13.007,11.862L17.207,14.762L17.207,15.562L17.207,15.562"],
        @"script": @[@"M14,2L6,2C4.9,2 4,2.9 4,4L4,20C4,21.1 4.9,22 6,22L18,22C19.1,22 20,21.1 20,20L20,8L14,2", @"M12.166,15.215L7.566,18.315L7.566,16.772L10.644,14.715L7.566,12.686L7.566,11.115L12.166,14.215L12.166,15.215L12.166,15.215", @"M16.52,18.315L11.784,18.315L11.784,16.965L16.52,16.965L16.52,18.315"],
        @"java": @[@"M 70.9 20 C 68.3 21.8 65.7 23.4 62.8 25.8 C 60.8 27.5 56.8 29.9 56.6 33.1 C 56.4 37.9 63.8 42.4 59.8 48.7 C 58.3 51.1 55.7 52.1 52.6 53.4 C 52.1 52.8 53.3 52.1 53.9 51.5 C 58.8 44.1 48.8 41.7 50 32.9 C 51.3 24.2 61.4 21.2 70.9 20 Z M 38.9 49.9 C 36.7 50.8 32.7 51.2 30.9 53.4 C 32.7 54.8 35.3 54.8 37.6 54.8 C 47.3 55.3 59.5 54.4 67.6 53.1 C 67.9 53.7 66.5 54.7 65.7 55.4 C 60.4 59.2 44.2 60.2 33 59.4 C 29.3 59.3 20.6 58.2 20.6 54.8 C 20.5 50.8 31.1 50.3 35.3 50 C 36.1 50 37.8 49.7 38.9 49.9 Z M 34.1 60.2 C 35.3 60.3 33.4 60.9 33.8 61.7 C 37.6 65.7 50 64.5 55.9 63.4 C 57.2 63.1 58.5 62.3 59.5 62.4 C 61.7 62.5 63.2 65.2 65.1 65.6 C 58.2 68.7 44.8 70.3 34.8 68.5 C 32.4 67.9 27.8 66.5 27.8 64.5 C 27.6 61.7 32.2 60.5 34.1 60.1 Z M 37.1 69.6 C 37.9 69.8 36.9 70.2 36.9 70.5 C 39 74.1 49.3 72.8 54.6 71.7 C 55.6 71.4 56.7 70.6 57.5 70.7 C 60.2 70.8 61.3 73.7 63.5 74.1 C 56.2 78.6 38.5 80.5 31.1 74.8 C 30.8 70.7 34.1 70.3 37.1 69.6 Z M 30.5 76.5 C 28.3 76.9 22.6 76.2 22.4 79.2 C 22.4 80.3 24.4 81.7 25.7 82.2 C 33 85 48.2 85.4 60.6 84.1 C 66.3 83.3 77.1 81.3 75.7 75.5 C 77.4 75.7 78.9 76.8 79.1 78.6 C 79.8 84.8 65.3 87.4 59.5 88.2 C 46.7 89.5 30.7 89.3 20.9 85.8 C 17.8 84.8 13.9 82.7 14 79.6 C 14.2 74.5 26.6 73 30.5 76.5 Z M 50 95.5 C 41.3 94.6 33 93.2 26.2 90.2 C 44.4 94.6 71 94.3 83.7 84.9 C 84.4 84.4 85 83.5 86.1 83.5 C 82.8 93.2 70.5 93.9 59.8 95.5 L 50 95.5 Z M 55.9 4.4 C 57.5 5.9 58.7 8.7 58.7 11.8 C 58.7 20.6 49.3 25.8 44.8 31.6 C 43.7 33.1 42.5 35.1 42.5 37.2 C 42.6 42 47.4 47.5 49.3 51.5 C 46.1 49.3 42.2 46.5 39.5 43.1 C 36.7 39.8 33.9 34.6 36.5 29.9 C 40.2 22.9 51.5 18.8 55.5 11.3 C 56.5 9.4 57.2 6.6 55.9 4.4 Z M 69.6 52.1 C 74.2 48 82.3 49.7 82.6 56.4 C 82.9 64.5 74.2 68.9 67.9 69.3 C 70.9 66.5 78.5 62.1 77.1 55.5 C 76.4 53 73.2 51.5 69.6 52.1 "],
        @"unknown": @[@"M6,2c-1.1,0 -1.99,0.9 -1.99,2L4,20c0,1.1 0.89,2 1.99,2L18,22c1.1,0 2,-0.9 2,-2L20,8l-6,-6L6,2"],
        // 新增图标（用户提供 SVG，24 viewBox）：压缩包（棕色底）/ 音乐（红色底）
        @"archive": @[@"M20.54,5.23l-1.39,-1.68C18.88,3.21 18.47,3 18,3H6c-0.47,0 -0.88,0.21 -1.16,0.55L3.46,5.23C3.17,5.57 3,6.02 3,6.5V19c0,1.1 0.9,2 2,2h14c1.1,0 2,-0.9 2,-2V6.5c0,-0.48 -0.17,-0.93 -0.46,-1.27zM12,17.5L6.5,12H10v-2h4v2h3.5L12,17.5zM5.12,5l0.81,-1h12l0.94,1H5.12z"],
        @"music": @[@"M12,3v9.28c-0.47,-0.17 -0.97,-0.28 -1.5,-0.28C8.01,12 6,14.01 6,16.5S8.01,21 10.5,21c2.31,0 4.2,-1.75 4.45,-4H15V6h4V3h-7z"],
        @"settings": @[@"M19.43,12.98c0.04,-0.32 0.07,-0.64 0.07,-0.98s-0.03,-0.66 -0.07,-0.98l2.11,-1.65c0.19,-0.15 0.24,-0.42 0.12,-0.64l-2,-3.46c-0.12,-0.22 -0.39,-0.3 -0.61,-0.22l-2.49,1c-0.52,-0.4 -1.08,-0.73 -1.69,-0.98l-0.38,-2.65C14.46,2.18 14.25,2 14,2h-4c-0.25,0 -0.46,0.18 -0.49,0.42l-0.38,2.65c-0.61,0.25 -1.17,0.59 -1.69,0.98l-2.49,-1c-0.23,-0.09 -0.49,0 -0.61,0.22l-2,3.46c-0.13,0.22 -0.07,0.49 0.12,0.64l2.11,1.65c-0.04,0.32 -0.07,0.65 -0.07,0.98s0.03,0.66 0.07,0.98l-2.11,1.65c-0.19,0.15 -0.24,0.42 -0.12,0.64l2,3.46c0.12,0.22 0.39,0.3 0.61,0.22l2.49,-1c0.52,0.4 1.08,0.73 1.69,0.98l0.38,2.65c0.03,0.24 0.24,0.42 0.49,0.42h4c0.25,0 0.46,-0.18 0.49,-0.42l0.38,-2.65c0.61,-0.25 1.17,-0.59 1.69,-0.98l2.49,1c0.23,0.09 0.49,0 0.61,-0.22l2,-3.46c0.12,-0.22 0.07,-0.49 -0.12,-0.64l-2.11,-1.65", @"M12,15.5c-1.93,0 -3.5,-1.57 -3.5,-3.5s1.57,-3.5 3.5,-3.5 3.5,1.57 3.5,3.5 -1.57,3.5 -3.5,3.5"],
        @"more": @[@"M279.7,512.2C279.6,554.8 245.2,589.3 202.3,589.2C159.7,589.1 125.1,554.4 125.2,511.7C125.2,469.2 160,434.6 202.8,434.7C245.3,434.8 279.7,469.3 279.7,512.2", @"M821.3,434.8C864,434.8 898.7,469.3 898.7,511.9C898.8,554.5 864.2,589.3 821.5,589.3C778.7,589.3 744.1,554.9 744.1,512.2C744.1,469.3 778.5,434.8 821.3,434.8", @"M511.9,589.3C469.2,589.3 434.3,554.3 434.5,511.9C434.8,469.2 469.3,434.8 512.1,434.8C554.6,434.8 589.4,469.6 589.3,512.2C589.2,554.7 554.5,589.3 511.9,589.3"],
        @"save": @[@"M17,3L5,3c-1.11,0 -2,0.9 -2,2v14c0,1.1 0.89,2 2,2h14c1.1,0 2,-0.9 2,-2L21,7l-4,-4", @"M12,19c-1.66,0 -3,-1.34 -3,-3s1.34,-3 3,-3 3,1.34 3,3 -1.34,3 -3,3"],
        @"sync": @[@"M17.5,4.7v3.2h-7.5v2.2h7.5v3.2L21.9,9zM6.5,11.3v3.2h7.5v2.2h-7.5v3.2L2.1,15.6z"],   // 同步：上下双箭头（单色）
        @"sync_down": @[@"M6.5,11.3v3.2h7.5v2.2h-7.5v3.2L2.1,15.6z"],   // 同步图标下箭头（朝左）
        @"hamburger": @[@"M3,18h18v-2L3,16v2zM3,13h18v-2L3,11v2zM3,6v2h18L21,6L3,6z"],
        @"dots3": @[@"M12,8c1.1,0 2,-0.9 2,-2s-0.9,-2 -2,-2 -2,0.9 -2,2 0.9,2 2,2zM12,10c-1.1,0 -2,0.9 -2,2s0.9,2 2,2 2,-0.9 2,-2 -0.9,-2 -2,-2zM12,16c-1.1,0 -2,0.9 -2,2s0.9,2 2,2 2,-0.9 2,-2 -0.9,-2 -2,-2z"],
        @"select_all": @[@"M3,5h2L5,3c-1.1,0 -2,0.9 -2,2zM3,13h2v-2L3,11v2zM7,21h2v-2L7,19v2zM3,9h2L5,7L3,7v2zM13,3h-2v2h2L13,3zM19,3v2h2c0,-1.1 -0.9,-2 -2,-2zM5,21v-2L3,19c0,1.1 0.9,2 2,2zM3,17h2v-2L3,15v2zM9,3L7,3v2h2L9,3zM11,21h2v-2h-2v2zM19,13h2v-2h-2v2zM19,21c1.1,0 2,-0.9 2,-2h-2v2zM19,9h2L21,7h-2v2zM19,17h2v-2h-2v2zM15,21h2v-2h-2v2zM15,5h2L17,3h-2v2zM7,17h10L17,7L7,7v10zM9,9h6v6L9,15L9,9z"],
        @"chevron_right": @[@"M10,6l-1.4,1.4 4.6,4.6 -4.6,4.6 1.4,1.4 6,-6z"],
        @"chevron_left": @[@"M14,6l1.4,1.4 -4.6,4.6 4.6,4.6 -1.4,1.4 -6,-6z"],
        @"android": @[@"M6,18c0,0.55 0.45,1 1,1h1v3.5c0,0.83 0.67,1.5 1.5,1.5s1.5,-0.67 1.5,-1.5L11,19h2v3.5c0,0.83 0.67,1.5 1.5,1.5s1.5,-0.67 1.5,-1.5L16,19h1c0.55,0 1,-0.45 1,-1L18,8L6,8v10zM3.5,8C2.67,8 2,8.67 2,9.5v7c0,0.83 0.67,1.5 1.5,1.5S5,17.33 5,16.5v-7C5,8.67 4.33,8 3.5,8zM20.5,8c-0.83,0 -1.5,0.67 -1.5,1.5v7c0,0.83 0.67,1.5 1.5,1.5s1.5,-0.67 1.5,-1.5v-7c0,-0.83 -0.67,-1.5 -1.5,-1.5zM15.53,2.16l1.3,-1.3c0.2,-0.2 0.2,-0.51 0,-0.71 -0.2,-0.2 -0.51,-0.2 -0.71,0l-1.48,1.48C13.85,1.23 12.95,1 12,1c-0.96,0 -1.86,0.23 -2.66,0.63L7.85,0.15c-0.2,-0.2 -0.51,-0.2 -0.71,0 -0.2,0.2 -0.2,0.51 0,0.71l1.31,1.31C6.97,3.26 6,5.01 6,7h12c0,-1.99 -0.97,-3.75 -2.47,-4.84zM10,5L9,5L9,4h1v1zM15,5h-1L14,4h1v1z"],
        @"send": @[@"M2.01,21L23,12 2.01,3 2,10l15,2 -15,2z"],
        // D2：FAB 图标（24dp viewport，白 path，按 APK vector 原样）
        @"fab_menu": @[@"M 19 2.61 L 14.82 2.61 C 14.4 1.45 13.3 0.61 12 0.61 C 10.7 0.61 9.6 1.45 9.18 2.61 L 5 2.61 C 3.9 2.61 3 3.51 3 4.61 L 3 20.23 C 3 21.33 3.9 22.23 5 22.23 L 19 22.23 C 20.1 22.23 21 21.33 21 20.23 L 21 4.61 C 21 3.51 20.1 2.61 19 2.61 Z M 12 2.61 C 12.55 2.61 13 3.06 13 3.61 C 13 4.16 12.55 4.61 12 4.61 C 11.45 4.61 11 4.16 11 3.61 C 11 3.06 11.45 2.61 12 2.61 Z M 19 20.23 L 5 20.23 L 5 4.61 L 7 4.61 L 7 7.61 L 17 7.61 L 17 4.61 L 19 4.61 L 19 20.23 Z"],
        @"plus": @[@"M19,13h-6v6h-2v-6H5v-2h6V5h2v6h6v2z"],
        @"fab_plus": @[@"M19,6.41L17.59,5 12,10.59 6.41,5 5,6.41 10.59,12 5,17.59 6.41,19 12,13.41 17.59,19 19,17.59 13.41,12z"],
        @"arrow_up": @[@"M4,12l1.41,1.41L11,7.83V20h2V7.83l5.58,5.59L20,12l-8,-8 -8,8z"],   // 向上（尖端朝上，Material arrow_upward）
        @"terminal": @[@"M 765.5 106.4 L 258.5 106.4 C 174.5 106.4 106.4 174.5 106.4 258.5 L 106.4 765.5 C 106.4 849.5 174.5 917.6 258.5 917.6 L 765.5 917.6 C 849.5 917.6 917.6 849.5 917.6 765.5 L 917.6 258.5 C 917.6 174.5 849.5 106.4 765.5 106.4 Z M 816.2 765.5 C 816.2 793.5 793.6 816.2 765.5 816.2 L 258.5 816.2 C 230.5 816.2 207.8 793.5 207.8 765.5 L 207.8 258.5 C 207.8 230.5 230.5 207.8 258.5 207.8 L 765.5 207.8 C 793.6 207.8 816.2 230.5 816.2 258.5 L 816.2 765.5 Z M 432.1 462.8 C 422.9 462.8 417 459.6 410.8 453.4 L 319.1 362 C 306.9 349.7 306.9 331.2 319.1 319.2 C 331.2 306.9 349.7 306.9 362 319.2 L 453.4 410.9 C 465.8 423 465.8 441.3 453.4 453.4 C 447.3 459.6 441.2 462.8 432.1 462.8 Z M 340.4 554.3 C 331.2 554.3 325.2 551.2 319.1 545.3 C 306.9 533 306.9 514.6 319.1 502.4 L 410.8 410.9 C 422.9 398.7 441.2 398.7 453.4 410.9 C 465.8 423 465.8 441.3 453.4 453.4 L 362 545.3 C 355.7 551.2 349.7 554.3 340.4 554.3 Z M 615.4 554.3 L 493.2 554.3 C 474.9 554.3 462.7 542.2 462.7 523.9 C 462.7 505.4 474.9 493.3 493.2 493.3 L 615.4 493.3 C 633.8 493.3 646.1 505.4 646.1 523.9 C 646.1 542.2 633.8 554.3 615.4 554.3 "],
        @"github": @[@"M21.895,12.247C21.895,14.459 21.267,16.446 20.007,18.211C18.75,19.976 17.124,21.196 15.131,21.875C14.899,21.919 14.73,21.889 14.622,21.783C14.516,21.679 14.459,21.536 14.462,21.387L14.462,18.6C14.462,17.747 14.238,17.119 13.792,16.725C14.238,16.681 14.679,16.6 15.112,16.488C15.502,16.381 15.906,16.211 16.322,15.973C16.722,15.749 17.077,15.452 17.367,15.095C17.647,14.746 17.873,14.284 18.05,13.707C18.226,13.129 18.314,12.468 18.314,11.72C18.314,10.655 17.975,9.747 17.296,8.999C17.613,8.197 17.58,7.301 17.192,6.304C16.953,6.225 16.605,6.275 16.151,6.45C15.736,6.605 15.339,6.8 14.965,7.03L14.476,7.347C13.67,7.118 12.837,7.003 12.001,7.005C11.164,7.004 10.331,7.118 9.527,7.348C9.348,7.225 9.166,7.105 8.98,6.993C8.753,6.85 8.393,6.682 7.904,6.485C7.414,6.286 7.043,6.226 6.795,6.305C6.418,7.301 6.388,8.197 6.705,8.999C6.028,9.747 5.688,10.655 5.688,11.72C5.688,12.468 5.777,13.128 5.953,13.701C6.127,14.273 6.355,14.734 6.628,15.088C6.912,15.448 7.265,15.748 7.665,15.972C8.081,16.21 8.487,16.381 8.877,16.486C9.267,16.593 9.707,16.673 10.197,16.725C9.855,17.041 9.643,17.496 9.566,18.085C9.381,18.174 9.187,18.242 8.986,18.284C8.744,18.33 8.498,18.353 8.252,18.35C7.969,18.35 7.688,18.255 7.408,18.066C7.128,17.875 6.89,17.6 6.692,17.239C6.537,16.969 6.325,16.733 6.068,16.554C5.814,16.377 5.602,16.272 5.429,16.236L5.173,16.197C4.993,16.197 4.868,16.217 4.798,16.257C4.729,16.296 4.71,16.346 4.733,16.408C4.763,16.475 4.803,16.537 4.849,16.593C4.899,16.653 4.956,16.705 5.019,16.751L5.108,16.817C5.297,16.906 5.483,17.073 5.668,17.319C5.854,17.566 5.989,17.792 6.074,17.992L6.202,18.296C6.314,18.63 6.504,18.901 6.771,19.108C7.036,19.316 7.323,19.448 7.633,19.504C7.942,19.562 8.241,19.593 8.528,19.597C8.816,19.601 9.055,19.587 9.244,19.55L9.54,19.499C9.54,19.832 9.541,20.225 9.547,20.674L9.554,21.386C9.554,21.545 9.498,21.677 9.384,21.783C9.275,21.889 9.102,21.919 8.87,21.875C6.878,21.196 5.25,19.975 3.994,18.211C2.735,16.446 2.106,14.459 2.106,12.247C2.106,10.407 2.548,8.711 3.433,7.157C4.289,5.632 5.531,4.36 7.035,3.467C8.533,2.564 10.253,2.093 12.001,2.105C13.751,2.093 15.469,2.564 16.968,3.467C18.471,4.36 19.712,5.632 20.569,7.157C21.454,8.71 21.895,10.408 21.895,12.247"],
        // —— 官方 MT 图标补充（用户提供 SVG 原图）——
        @"invert": @[@"M9,7L7,7v2h2L9,7zM9,11L7,11v2h2v-2zM9,3c-1.11,0 -2,0.9 -2,2h2L9,3zM13,15h-2v2h2v-2zM19,3v2h2c0,-1.1 -0.9,-2 -2,-2zM13,3h-2v2h2L13,3zM9,17v-2L7,15c0,1.1 0.89,2 2,2zM19,13h2v-2h-2v2zM19,9h2L21,7h-2v2zM19,17c1.1,0 2,-0.9 2,-2h-2v2zM5,7L3,7v12c0,1.1 0.89,2 2,2h12v-2L5,19L5,7zM15,5h2L17,3h-2v2zM15,17h2v-2h-2v2z"],
        // 侧栏 iCloud 云盘（1024 网格）
        @"icloud": @[@"M 920.8 498.9 C 888.8 465 845.4 443.5 795.9 440.7 L 792.8 440.7 L 792 437.5 C 778.9 371.6 743.8 314.1 694.3 272.9 C 644.7 231.4 581.7 206.8 511.9 206.8 C 401 206.8 306 269 258.5 361.2 L 257.9 362.9 L 255.5 363.3 C 198.2 368.8 147.6 395.8 110.8 436.5 C 74.1 476.8 52.1 530.2 52.1 589.3 C 52.1 652.3 77.4 708.7 119 750.3 C 160.7 791.9 217.1 817.2 280 817.2 L 782.5 817.2 C 834.8 817.2 881.6 796.2 916.2 761.7 C 950.8 727.1 971.8 680.3 971.8 628 C 971.8 577.6 952.7 532.5 920.8 498.9 Z M 782.5 747.9 L 280 747.9 C 236.7 747.9 196.5 729.8 168 701.3 C 139.6 672.9 121.4 632.7 121.4 589.3 C 121.4 546 139.6 505.8 168 477.3 C 196.5 448.9 236.7 430.7 280 430.7 L 304.1 430.7 C 317.2 387 343.4 348.8 379.6 320.9 C 415.7 292.9 461.9 276.1 511.9 276.1 C 571.7 276.1 626.4 300.5 665.2 339.4 C 704.1 378.2 728.5 432.9 728.5 492.7 L 728.5 508 L 782.5 508 C 815.2 508 845.8 521.8 867.2 543.3 C 888.7 564.7 902.5 595.3 902.5 628 C 902.5 660.7 888.7 691.3 867.2 712.7 C 845.8 734.1 815.2 747.9 782.5 747.9 Z"],
        // 侧栏「内部储存」（24 网格，带槽口的文件夹）
        @"storage": @[@"M18,2h-8L4.02,8 4,20c0,1.1 0.9,2 2,2h12c1.1,0 2,-0.9 2,-2L20,4c0,-1.1 -0.9,-2 -2,-2zM12,8h-2L10,4h2v4zM15,8h-2L13,4h2v4zM18,8h-2L16,4h2v4z"],
        // 编辑器「上一步」弯箭头，下一步时左右翻转使用
        @"step_back": @[@"M12.5,8c-2.65,0 -5.05,0.99 -6.9,2.6L2,7v9h9l-3.62,-3.62c1.39,-1.16 3.16,-1.88 5.12,-1.88 3.54,0 6.55,2.31 7.6,5.5l2.37,-0.78C21.08,11.03 17.15,8 12.5,8z"],
        // 编辑器「图钉」
        @"pin": @[@"M381.298 418.828H223.595L186.02 457.1l155.61 158.377L63.418 960.605l356.04-265.838 154.71 157.41 38.813-39.51 2.407-157.972 238.838-313.29 71.685 73.013 34.695-35.28L650.421 63.395l-34.672 35.257 77.287 79.402-311.737 240.773z"],
        // 编辑器「笔」
        @"pen": @[@"M3,17.25V21h3.75L17.81,9.94l-3.75,-3.75L3,17.25zM20.71,7.04c0.39,-0.39 0.39,-1.02 0,-1.41l-2.34,-2.34c-0.39,-0.39 -1.02,-0.39 -1.41,0l-1.83,1.83 3.75,3.75 1.83,-1.83z"]
    };
}

// ---- SVG path 解析（M/L/H/V/C/S/Q/T/Z，支持相对命令）----
static CGFloat MTNum(NSString *s, NSUInteger *ip) {
    NSUInteger n = s.length, i = *ip;
    while (i < n) {
        unichar c = [s characterAtIndex:i];
        if (c == ' ' || c == ',' || c == '\t' || c == '\n' || c == '\r') i++;
        else break;
    }
    NSMutableString *acc = [NSMutableString string];
    while (i < n) {
        unichar c = [s characterAtIndex:i];
        if ((c >= '0' && c <= '9') || c == '.' || c == '-' || c == '+' || c == 'e' || c == 'E') {
            [acc appendFormat:@"%C", c];
            i++;
        } else break;
    }
    *ip = i;
    return acc.length ? acc.doubleValue : 0;
}


// SVG 椭圆弧（A 命令）转多段三次贝塞尔：旧解析器直接忽略 A，带圆角的图标会“穿模”
static void MTPathAppendArc(UIBezierPath *bp, CGPoint p0, CGPoint p1,
                            CGFloat rx, CGFloat ry, CGFloat rotDeg, BOOL largeArc, BOOL sweep) {
    if (!rx || !ry || (p0.x == p1.x && p0.y == p1.y)) { [bp addLineToPoint:p1]; return; }
    rx = fabs(rx); ry = fabs(ry);
    CGFloat phi = rotDeg * (CGFloat)M_PI / 180.0;
    CGFloat dx2 = (p0.x - p1.x) / 2.0, dy2 = (p0.y - p1.y) / 2.0;
    CGFloat x1p =  cos(phi) * dx2 + sin(phi) * dy2;
    CGFloat y1p = -sin(phi) * dx2 + cos(phi) * dy2;
    CGFloat lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry);
    if (lambda > 1) { CGFloat k = sqrt(lambda); rx *= k; ry *= k; }
    CGFloat sign = (largeArc != sweep) ? 1 : -1;
    CGFloat num = rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p;
    CGFloat den = rx * rx * y1p * y1p + ry * ry * x1p * x1p;
    CGFloat coef = den > 0 ? sign * sqrt(MAX(0, num / den)) : 0;
    CGFloat cxp = coef * (rx * y1p / ry);
    CGFloat cyp = coef * (-ry * x1p / rx);
    CGFloat cx = cos(phi) * cxp - sin(phi) * cyp + (p0.x + p1.x) / 2.0;
    CGFloat cy = sin(phi) * cxp + cos(phi) * cyp + (p0.y + p1.y) / 2.0;
    CGFloat theta1 = atan2((y1p - cyp) / ry, (x1p - cxp) / rx);
    CGFloat dtheta = atan2((-y1p - cyp) / ry, (-x1p - cxp) / rx) - theta1;
    if (!sweep && dtheta > 0) dtheta -= 2 * M_PI;
    if (sweep && dtheta < 0) dtheta += 2 * M_PI;
    NSInteger segs = (NSInteger)ceil(fabs(dtheta) / (M_PI / 2));
    if (segs < 1) segs = 1;
    CGFloat delta = dtheta / segs;
    CGFloat t = 4.0 / 3.0 * tan(delta / 4.0);
    for (NSInteger s2 = 0; s2 < segs; s2++) {
        CGFloat a1 = theta1 + s2 * delta;
        CGFloat a2 = a1 + delta;
        CGFloat cos1 = cos(a1), sin1 = sin(a1), cos2 = cos(a2), sin2 = sin(a2);
        CGPoint e1 = CGPointMake(cx + rx * cos1 * cos(phi) - ry * sin1 * sin(phi),
                                 cy + rx * cos1 * sin(phi) + ry * sin1 * cos(phi));
        CGPoint e2 = CGPointMake(cx + rx * cos2 * cos(phi) - ry * sin2 * sin(phi),
                                 cy + rx * cos2 * sin(phi) + ry * sin2 * cos(phi));
        CGPoint c1 = CGPointMake(e1.x - t * (rx * sin1 * cos(phi) + ry * cos1 * sin(phi)),
                                 e1.y - t * (rx * sin1 * sin(phi) - ry * cos1 * cos(phi)));
        CGPoint c2 = CGPointMake(e2.x + t * (rx * sin2 * cos(phi) + ry * cos2 * sin(phi)),
                                 e2.y + t * (rx * sin2 * sin(phi) - ry * cos2 * cos(phi)));
        [bp addCurveToPoint:e2 controlPoint1:c1 controlPoint2:c2];
    }
}

static UIBezierPath *MTPathFromData(NSString *d) {
    UIBezierPath *bp = [UIBezierPath bezierPath];
    NSUInteger i = 0, n = d.length;
    CGPoint cur = CGPointZero, start = CGPointZero, lastCtl = CGPointZero;
    BOOL haveCtl = NO;
    unichar lastCmd = 0;
    while (i < n) {
        unichar c = [d characterAtIndex:i];
        BOOL isCmd = ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'));
        if (isCmd) { lastCmd = c; i++; }
        else if (c == ' ' || c == ',' || c == '\t' || c == '\n' || c == '\r') { i++; continue; }
        else { c = lastCmd; }
        if (!c) continue;
        BOOL rel = (c >= 'a' && c <= 'z');
        unichar u = rel ? (unichar)(c - 32) : c;
        CGFloat x1 = 0, y1 = 0, x2 = 0, y2 = 0, x = 0, y = 0;
        switch (u) {
            case 'M': {
                x = MTNum(d, &i); y = MTNum(d, &i);
                if (rel) { cur.x += x; cur.y += y; } else { cur.x = x; cur.y = y; }
                start = cur;
                [bp moveToPoint:cur];
                lastCmd = rel ? 'l' : 'L';
                haveCtl = NO;
                break;
            }
            case 'L': {
                x = MTNum(d, &i); y = MTNum(d, &i);
                if (rel) { cur.x += x; cur.y += y; } else { cur.x = x; cur.y = y; }
                [bp addLineToPoint:cur];
                haveCtl = NO;
                break;
            }
            case 'H': {
                x = MTNum(d, &i);
                cur.x = rel ? cur.x + x : x;
                [bp addLineToPoint:cur];
                haveCtl = NO;
                break;
            }
            case 'V': {
                y = MTNum(d, &i);
                cur.y = rel ? cur.y + y : y;
                [bp addLineToPoint:cur];
                haveCtl = NO;
                break;
            }
            case 'C': {
                x1 = MTNum(d,&i); y1 = MTNum(d,&i); x2 = MTNum(d,&i); y2 = MTNum(d,&i);
                x = MTNum(d,&i); y = MTNum(d,&i);
                CGPoint c1 = rel ? CGPointMake(cur.x+x1, cur.y+y1) : CGPointMake(x1, y1);
                CGPoint c2 = rel ? CGPointMake(cur.x+x2, cur.y+y2) : CGPointMake(x2, y2);
                CGPoint e  = rel ? CGPointMake(cur.x+x,  cur.y+y)  : CGPointMake(x, y);
                [bp addCurveToPoint:e controlPoint1:c1 controlPoint2:c2];
                lastCtl = c2; haveCtl = YES;
                cur = e;
                break;
            }
            case 'S': {
                x1 = MTNum(d,&i); y1 = MTNum(d,&i); x = MTNum(d,&i); y = MTNum(d,&i);
                CGPoint c1 = haveCtl ? CGPointMake(2*cur.x-lastCtl.x, 2*cur.y-lastCtl.y) : cur;
                CGPoint c2 = rel ? CGPointMake(cur.x+x1, cur.y+y1) : CGPointMake(x1, y1);
                CGPoint e  = rel ? CGPointMake(cur.x+x,  cur.y+y)  : CGPointMake(x, y);
                [bp addCurveToPoint:e controlPoint1:c1 controlPoint2:c2];
                lastCtl = c2; haveCtl = YES;
                cur = e;
                break;
            }
            case 'Q': {
                x1 = MTNum(d,&i); y1 = MTNum(d,&i); x = MTNum(d,&i); y = MTNum(d,&i);
                CGPoint c = rel ? CGPointMake(cur.x+x1, cur.y+y1) : CGPointMake(x1, y1);
                CGPoint e = rel ? CGPointMake(cur.x+x, cur.y+y) : CGPointMake(x, y);
                [bp addQuadCurveToPoint:e controlPoint:c];
                lastCtl = c; haveCtl = YES;
                cur = e;
                break;
            }
            case 'T': {
                x = MTNum(d,&i); y = MTNum(d,&i);
                CGPoint c = haveCtl ? CGPointMake(2*cur.x-lastCtl.x, 2*cur.y-lastCtl.y) : cur;
                CGPoint e = rel ? CGPointMake(cur.x+x, cur.y+y) : CGPointMake(x, y);
                [bp addQuadCurveToPoint:e controlPoint:c];
                lastCtl = c; haveCtl = YES;
                cur = e;
                break;
            }
            case 'A': {
                CGFloat rx = MTNum(d,&i), ry = MTNum(d,&i), rotDeg = MTNum(d,&i);
                CGFloat largeArc = MTNum(d,&i), sweep = MTNum(d,&i);
                CGFloat ax = MTNum(d,&i), ay = MTNum(d,&i);
                CGPoint p0 = cur;
                CGPoint p1 = rel ? CGPointMake(cur.x + ax, cur.y + ay) : CGPointMake(ax, ay);
                MTPathAppendArc(bp, p0, p1, rx, ry, rotDeg, largeArc != 0, sweep != 0);
                cur = p1;
                haveCtl = NO;
                break;
            }
            case 'Z': {
                [bp closePath];
                cur = start;
                haveCtl = NO;
                break;
            }
            default: break;
        }
    }
    return bp;
}

@implementation MTFileVectorIcon

+ (BOOL)usesPNGIcons {
    // 默认 SVG（保持原样）；设置为 PNG 时优先用包内图片
    id v = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_icon_mode"];
    return v ? [v boolValue] : NO;
}

+ (void)setUsesPNGIcons:(BOOL)png {
    [[NSUserDefaults standardUserDefaults] setBool:png forKey:@"mt_icon_mode"];
}

+ (UIImage *)pngIconNamed:(NSString *)name size:(CGFloat)size color:(UIColor *)color {
    UIImage *src = [UIImage imageNamed:[NSString stringWithFormat:@"mt_action_%@", name]];
    if (!src) return nil;
    src = [src imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    CGSize sz = src.size;
    if (sz.width < 1 || sz.height < 1) return nil;
    CGFloat scale = size / MAX(sz.width, sz.height);
    CGSize draw = CGSizeMake(sz.width * scale, sz.height * scale);
    CGRect rect = CGRectMake((size - draw.width) / 2.0, (size - draw.height) / 2.0, draw.width, draw.height);
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, [UIScreen mainScreen].scale);
    [color setFill];
    UIRectFillUsingBlendMode(CGRectMake(0, 0, size, size), kCGBlendModeCopy);
    [src drawInRect:rect blendMode:kCGBlendModeDestinationIn alpha:1.0];
    UIImage *im = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return im;
}

// 官方 MT 图标（用户提供的 SVG 已预渲染成 PNG 放进 App 包，避免 path 解析误差）：
// 有 mt_off_<name> 就直接用图片，按目标色 template 着色，flippedH 时水平镜像
+ (UIImage *)officialIconNamed:(NSString *)name size:(CGFloat)size color:(UIColor *)color flippedH:(BOOL)flipH {
    static NSCache *ocache = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ ocache = [[NSCache alloc] init]; });
    NSString *key = [NSString stringWithFormat:@"off|%@|%.0f|%@|%d", name, size, color, (int)flipH];
    UIImage *hit = [ocache objectForKey:key];
    if (hit) return hit;
    UIImage *src = [UIImage imageNamed:[NSString stringWithFormat:@"mt_off_%@", name]];
    if (!src) return nil;
    src = [src imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    CGSize sz = src.size;
    if (sz.width < 1 || sz.height < 1) return nil;
    CGFloat scale = size / MAX(sz.width, sz.height);
    CGSize draw = CGSizeMake(sz.width * scale, sz.height * scale);
    CGRect rect = CGRectMake((size - draw.width) / 2.0, (size - draw.height) / 2.0, draw.width, draw.height);
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, [UIScreen mainScreen].scale);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    [color setFill];
    UIRectFillUsingBlendMode(CGRectMake(0, 0, size, size), kCGBlendModeCopy);
    if (flipH) {
        CGContextTranslateCTM(ctx, size, 0);
        CGContextScaleCTM(ctx, -1, 1);
    }
    [src drawInRect:rect blendMode:kCGBlendModeDestinationIn alpha:1.0];
    UIImage *im = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (im) [ocache setObject:im forKey:key];
    return im;
}

+ (UIImage *)iconNamed:(NSString *)name size:(CGFloat)size color:(UIColor *)color {
    return [self iconNamed:name size:size color:color flippedH:NO];
}

// flippedH：左右镜像（「下一步」直接用「上一步」弯箭头翻过来，保证两个图标同源）
+ (UIImage *)iconNamed:(NSString *)name size:(CGFloat)size color:(UIColor *)color flippedH:(BOOL)flipH {
    // 官方图优先（预渲染 PNG，像素与官方一致）
    UIImage *official = [self officialIconNamed:name size:size color:color flippedH:flipH];
    if (official) return official;
    if ([self usesPNGIcons]) {
        static NSCache *pcache = nil;
        if (!pcache) pcache = [[NSCache alloc] init];
        NSString *pk = [NSString stringWithFormat:@"png|%@|%.0f|%@", name, size, color];
        UIImage *pim = [pcache objectForKey:pk];
        if (!pim) {
            pim = [self pngIconNamed:name size:size color:color];
            if (pim) [pcache setObject:pim forKey:pk];
        }
        if (pim) return pim;   // 没有对应 PNG 时回退 SVG
    }
    NSArray<NSString *> *paths = MTIconData()[name];
    if (!paths.count) return nil;
    static NSCache *cache = nil;
    if (!cache) cache = [[NSCache alloc] init];
    NSString *key = [NSString stringWithFormat:@"svg|%@|%.0f|%@|%d", name, size, color, (int)flipH];
    UIImage *im = [cache objectForKey:key];
    if (im) return im;
    UIBezierPath *bp = [UIBezierPath bezierPath];
    bp.usesEvenOddFillRule = YES;   // 多子路径图标（终端等）按奇偶规则挖空，避免实心方块
    for (NSString *d in paths) [bp appendPath:MTPathFromData(d)];
    if (flipH) [bp applyTransform:CGAffineTransformMakeScale(-1, 1)];   // 先镜像再按外框缩放，避免复合变换顺序歧义
    CGRect bb = bp.bounds;
    if (bb.size.width < 0.001 || bb.size.height < 0.001) return nil;
    // 关键：Material 图标都是 24×24 viewBox，之前按“实际笔画外框”缩放会把留白吃掉，
    // 图标看起来忽大忽小、甚至超出按钮边界（穿模）。这里统一按 24 网格缩放。
    CGRect frame = CGRectMake(0, 0, 24, 24);
    // 光学补偿：Material 的 add（十字）只有 14/24 宽，直接画会比同排图标细一圈；
    // 少量“天生偏小”的图标按目标占比放大，其余保持 24 网格原尺寸。
    // plus 保持 24 网格原比例（横竖都短，别再放大）；真正偏小的是箭头类，按各自外框补齐到 24 网格的 75%
    NSDictionary *optScale = @{@"plus": @1.0, @"fab_plus": @1.0,
                               @"chevron_left": @1.45, @"chevron_right": @1.45,
                               @"arrow_up": @1.12, @"arrow_down": @1.12,
                               @"dots3": @1.12, @"hamburger": @1.0, @"sync": @1.0,
                               @"invert": @1.0, @"select_all": @1.0, @"icloud": @1.0, @"storage": @1.0,
                               @"step_back": @1.0, @"pin": @0.92, @"pen": @1.0};
    CGFloat opt = [optScale[name] floatValue];
    if (opt <= 0) opt = 1.0;
    if (bb.size.width > 26 || bb.size.height > 26) frame = bb;   // 非 24 网格的大坐标系图标（如 512/1024）
    CGFloat baseScale = size / MAX(frame.size.width, frame.size.height);
    CGFloat scale = baseScale * opt;
    // 补偿后在框内居中（超出也不裁切，居中留边一致）
    CGAffineTransform t = CGAffineTransformMakeTranslation(-frame.origin.x, -frame.origin.y);
    t = CGAffineTransformScale(t, scale, scale);
    t = CGAffineTransformTranslate(t, (size - frame.size.width*baseScale*opt)/2.0, (size - frame.size.height*baseScale*opt)/2.0);
    [bp applyTransform:t];
    // iOS16 上 UIGraphicsImageRenderer 会走 CoreImage GL 上下文（CI::GLContext）导致爆栈崩溃，改用经典位图上下文
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, [UIScreen mainScreen].scale);
    [color setFill];
    [bp fill];
    im = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    [cache setObject:im forKey:key];
    return im;
}

// 同步主文件夹图标：上箭头（旋转180=朝右）+ 下箭头（朝左），两色
+ (UIImage *)syncIconUpperColor:(UIColor *)up lowerColor:(UIColor *)low size:(CGFloat)size {
    static NSCache *cache = nil;
    if (!cache) cache = [[NSCache alloc] init];
    NSString *key = [NSString stringWithFormat:@"sync2|%.0f|%@|%@", size, up, low];
    UIImage *im = [cache objectForKey:key];
    if (im) return im;
    // 下箭头（原版，朝左，位于下半）
    UIBezierPath *down = MTPathFromData(@"M6.5,11.3v3.2h7.5v2.2h-7.5v3.2L2.1,15.6z");
    // 上箭头：同 path 绕 (12,12) 旋转 180°（朝右，位于上半）
    UIBezierPath *up2 = MTPathFromData(@"M6.5,11.3v3.2h7.5v2.2h-7.5v3.2L2.1,15.6z");
    CGAffineTransform rot = CGAffineTransformTranslate(CGAffineTransformMakeRotation(M_PI), 12, 12);
    rot = CGAffineTransformTranslate(rot, -12, -12);
    [up2 applyTransform:rot];
    // 统一缩放居中
    CGRect bb = UIEdgeInsetsInsetRect(CGRectUnion(down.bounds, up2.bounds), UIEdgeInsetsZero);
    if (bb.size.width < 0.001 || bb.size.height < 0.001) return nil;
    CGFloat scale = size / MAX(bb.size.width, bb.size.height);
    CGAffineTransform t = CGAffineTransformMakeTranslation(-bb.origin.x, -bb.origin.y);
    t = CGAffineTransformScale(t, scale, scale);
    t = CGAffineTransformTranslate(t, (size - bb.size.width*scale)/2.0, (size - bb.size.height*scale)/2.0);
    [down applyTransform:t];
    [up2 applyTransform:t];
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, [UIScreen mainScreen].scale);
    [up setFill];   [up2 fill];   // 上箭头：同步方向正常色
    [low setFill];  [down fill];  // 下箭头：非同步方向灰
    im = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    [cache setObject:im forKey:key];
    return im;
}

// 品牌图标（多色，不做模板着色）：微信支付 / 支付宝
+ (UIImage *)brandIconNamed:(NSString *)name size:(CGFloat)size {
    BOOL wx = [name isEqualToString:@"wechat"];
    BOOL ali = [name isEqualToString:@"alipay"];
    if (!wx && !ali) return nil;
    static NSCache *bcache = nil;
    if (!bcache) bcache = [[NSCache alloc] init];
    NSString *key = [NSString stringWithFormat:@"brand|%@|%.0f", name, size];
    UIImage *im = [bcache objectForKey:key];
    if (im) return im;
    UIColor *bg = wx ? [UIColor colorWithRed:0x40/255.0 green:0xBA/255.0 blue:0x49/255.0 alpha:1.0]
                     : [UIColor whiteColor];
    UIColor *glyph = wx ? [UIColor whiteColor]
                        : [UIColor colorWithRed:0x4B/255.0 green:0xA4/255.0 blue:0xE4/255.0 alpha:1.0];
    NSString *path = wx
        ? @"M77.2,119.8c-2.6,1.4 -5.9,0.2 -7.5,-2.4l-0.5,-0.7L53.9,83.1c-0.2,-0.2 -0.2,-0.7 -0.2,-1.2c0,-0.7 0.2,-1.4 0.7,-1.9c0.5,-0.5 1.2,-0.9 1.9,-0.7c0.7,0 1.2,0.2 1.6,0.5L76,92.7c2.1,1.4 4.9,1.9 7.5,0.9l85.2,-37.9c-15.3,-17.9 -40.5,-29.6 -68.9,-29.6c-46.6,0 -84.2,31.5 -84.2,70.4c0,21.2 11.3,40.2 29.2,53.2c1.4,0.9 2.4,2.8 2.4,4.5c0,0.7 0,1.2 -0.2,1.9l-3.8,14.1c-0.2,0.7 -0.5,1.4 -0.5,2.1c0,1.6 1.2,2.8 2.8,2.8c0.5,0 1.2,-0.2 1.6,-0.5L65.4,164c2.1,-1.4 4.7,-1.6 7.1,-0.9c8.9,2.6 18.1,3.8 27.5,3.8c46.6,0 84.2,-31.5 84.2,-70.1c0,-11.5 -3.3,-22.8 -9.6,-32.5l-96.9,55.3L77.2,119.8L77.2,119.8z"
        : @"M48.6,108.6c18.5,-1.8 35.6,5.2 55.8,15.1c-14.2,18.5 -32.3,30.1 -50.4,30.1c-31.1,0 -40.3,-24.5 -24.9,-37.9C34.2,111.4 43.6,109.1 48.6,108.6L48.6,108.6zM164.7,125.6c-8,-2.7 -18.7,-6.8 -30.7,-11.1c7.2,-12.5 12.9,-26.7 16.7,-42.2h-39.4V58.1h48.3v-7.9h-48.3V26.5H91.5c-3.5,0 -3.5,3.4 -3.5,3.4v20.3H39.2v7.9h48.8v14.2H47.7v7.9H126c-2.8,9.6 -6.5,18.8 -11.3,27.5c-25.4,-8.4 -52.5,-15.2 -69.5,-11c-10.9,2.7 -17.9,7.5 -22,12.5c-18.9,23 -5.3,57.9 34.6,57.9c23.6,0 46.3,-13.2 63.9,-34.8C148,145 200,166.7 200,166.7v1.3c0,17.7 -14.3,32 -32,32H32c-17.7,0 -32,-14.3 -32,-32c0,0 0,0 0,0V32C0,14.3 14.3,0 32,0c0,0 0,0 0,0H168c17.7,0 32,14.3 32,32v103.7C200,135.7 193.5,135.2 164.7,125.6L164.7,125.6z";
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, [UIScreen mainScreen].scale);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    UIBezierPath *clip = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, size, size) cornerRadius:size * 0.22];
    CGContextSaveGState(ctx);
    [clip addClip];
    [bg setFill];
    UIRectFill(CGRectMake(0, 0, size, size));
    UIBezierPath *g = MTPathFromData(path);
    CGRect bb = CGRectMake(0, 0, 200, 200);   // 两个品牌图标都是 200 网格
    CGFloat s = size / 200.0;
    [g applyTransform:CGAffineTransformMakeScale(s, s)];
    (void)bb;
    [glyph setFill];
    [g fill];
    CGContextRestoreGState(ctx);
    im = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    [bcache setObject:im forKey:key];
    return im;
}

@end
