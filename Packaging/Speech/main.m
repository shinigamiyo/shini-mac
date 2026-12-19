#import <Foundation/Foundation.h>
#import <AudioToolbox/AudioToolbox.h>
#include "offline.h"

enum { rate = 16000, maximum = 130 * rate };

// Short live clips and longer imports share the same decoder.
static int readAudio(NSString *path, float *pcm) {
    ExtAudioFileRef file = NULL;
    NSURL *url = [NSURL fileURLWithPath:path];
    if (ExtAudioFileOpenURL((__bridge CFURLRef)url, &file)) return -1;
    AudioStreamBasicDescription fmt = {
        .mSampleRate = rate, .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagsNativeFloatPacked, .mFramesPerPacket = 1,
        .mBytesPerFrame = 4, .mBytesPerPacket = 4, .mChannelsPerFrame = 1, .mBitsPerChannel = 32
    };
    int total = 0;
    if (ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat, sizeof(fmt), &fmt)) {
        total = -1;
    } else {
        while (total < maximum) {
            UInt32 count = MIN(8192, maximum - total);
            AudioBufferList list = { 1, { {1, count * 4, pcm + total} } };
            if (ExtAudioFileRead(file, &count, &list)) { total = -1; break; }
            if (!count) break;
            total += count;
        }
    }
    ExtAudioFileDispose(file);
    return total == maximum ? -1 : total;
}

static double power(const float *pcm, int n) {
    double sum = 0;
    for (int i = 0; i < n; ++i) sum += pcm[i] * pcm[i];
    return sum / n;
}

// Prefer a quiet 200 ms interval to cutting through a word. Keep the final tail.
static int boundary(const float *pcm, int remaining) {
    if (remaining <= 25 * rate) return remaining;
    int cut = 22 * rate;
    double lowest = INFINITY;
    for (int i = 22 * rate; i >= 13 * rate; i -= rate / 20) {
        double energy = power(pcm + i - rate / 10, rate / 5);
        if (energy < lowest) { lowest = energy; cut = i; }
        if (energy < 1e-7) break;
    }
    return cut;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc < 7 || argc > 10 || strcmp(SherpaOnnxGetVersionStr(), "2.0.3") != 0) return 2;
        SherpaOnnxOfflineRecognizerConfig config = {0};
        config.feat_config.sample_rate = rate;
        config.feat_config.feature_dim = 80;
        config.model_config.provider = "cpu";
        config.model_config.num_threads = 2;
        config.model_config.tokens = argv[4];
        config.decoding_method = "greedy_search";
        config.max_active_paths = 4;
        if (*argv[3]) {
            config.model_config.model_type = "nemo_transducer";
            config.model_config.transducer.encoder = argv[1];
            config.model_config.transducer.decoder = argv[2];
            config.model_config.transducer.joiner = argv[3];
        } else {
            config.model_config.whisper.encoder = argv[1];
            config.model_config.whisper.decoder = argv[2];
            config.model_config.whisper.language = argv[5];
            config.model_config.whisper.task = "transcribe";
            config.model_config.whisper.tail_paddings = -1;
        }
        const SherpaOnnxOfflineRecognizer *model = SherpaOnnxCreateOfflineRecognizer(&config);
        if (!model) return 3;
        // Activation validates that the runtime can actually load the chosen files.
        if (!*argv[6]) { SherpaOnnxDestroyOfflineRecognizer(model); return 0; }
        NSMutableData *buffer = [NSMutableData dataWithLength:maximum * sizeof(float)];
        float *pcm = buffer.mutableBytes;
        NSMutableArray *batch = [NSMutableArray array];
        for (int file = 6; file < argc; ++file) {
            int n = readAudio([NSString stringWithUTF8String:argv[file]], pcm);
            if (n <= 0) return 4;
            NSMutableArray *lines = [NSMutableArray array];
            for (int i = 0; i < n;) {
                int length = boundary(pcm + i, n - i);
                int start = i;
                i += length;
                if (power(pcm + start, length) < 1e-8) continue;
                const SherpaOnnxOfflineStream *stream = SherpaOnnxCreateOfflineStream(model);
                if (!stream) return 5;
                SherpaOnnxAcceptWaveformOffline(stream, rate, pcm + start, length);
                SherpaOnnxDecodeOfflineStream(model, stream);
                const SherpaOnnxOfflineRecognizerResult *result = SherpaOnnxGetOfflineStreamResult(stream);
                if (!result || !result->text) return 6;
                NSString *text = [NSString stringWithUTF8String:result->text];
                if (text.length) {
                    NSMutableDictionary *line = [@{@"start":@(start/(double)rate), @"end":@(i/(double)rate), @"text":text} mutableCopy];
                    if (*argv[3] && result->timestamps && result->tokens_arr && result->count > 0) {
                        NSMutableArray *pieces = [NSMutableArray array];
                        for (int k = 0; k < result->count; ++k) {
                            const char *token = result->tokens_arr[k];
                            NSString *piece = token ? [NSString stringWithUTF8String:token] : nil;
                            double time = result->timestamps[k];
                            double duration = result->durations ? result->durations[k] : 0;
                            if (!piece || !isfinite(time)) break;
                            [pieces addObject:@{@"text":piece, @"at":@(time),
                                                @"duration":@(isfinite(duration) ? duration : 0)}];
                        }
                        if (pieces.count == (NSUInteger)result->count) line[@"pieces"] = pieces;
                    }
                    [lines addObject:line];
                }
                SherpaOnnxDestroyOfflineRecognizerResult(result);
                SherpaOnnxDestroyOfflineStream(stream);
            }
            [batch addObject:lines];
        }
        SherpaOnnxDestroyOfflineRecognizer(model);
        NSData *json = [NSJSONSerialization dataWithJSONObject:(argc == 7 ? batch.firstObject : batch) options:0 error:NULL];
        if (!json || fwrite(json.bytes, 1, json.length, stdout) != json.length) return 7;
        return 0;
    }
}
