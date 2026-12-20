#import "AceStepBridgeWrapper.h"

#import <AudioToolbox/AudioToolbox.h>
#import <TargetConditionals.h>
#if TARGET_OS_IOS
#import <os/proc.h>
#else
#import <mach/mach.h>
#endif

#ifdef ACESTEP_NATIVE_AVAILABLE
#import "acestep_bridge.h"

typedef struct {
    __unsafe_unretained GhmAceStepProgressBlock progressBlock;
    __unsafe_unretained GhmAceStepCancelBlock cancelBlock;
} GhmBridgeContext;

static void ghm_progress_trampoline(const char * phase, double progress, const char * message, void * user_data) {
    @autoreleasepool {
        GhmBridgeContext * ctx = (GhmBridgeContext *)user_data;
        if (!ctx || !ctx->progressBlock) {
            return;
        }
        NSString * pStr = phase ? [NSString stringWithUTF8String:phase] : @"";
        NSString * mStr = message ? [NSString stringWithUTF8String:message] : @"";
        ctx->progressBlock(pStr ?: @"", progress, mStr ?: @"");
    }
}

static bool ghm_cancel_trampoline(void * user_data) {
    GhmBridgeContext * ctx = (GhmBridgeContext *)user_data;
    if (!ctx || !ctx->cancelBlock) {
        return false;
    }
    return ctx->cancelBlock() ? true : false;
}
#endif

static NSString * ghm_str(NSDictionary * cfg, NSString * key, NSString * def) {
    id val = cfg[key];
    if ([val isKindOfClass:[NSString class]]) {
        return (NSString *)val;
    }
    return def;
}

#ifdef ACESTEP_NATIVE_AVAILABLE
static NSString * ghm_convert_to_wav48k(NSString * srcPath) {
    NSString * ext = [[srcPath pathExtension] lowercaseString];
    if (ext.length == 0 || [ext isEqualToString:@"wav"] || [ext isEqualToString:@"mp3"]) {
        return nil;
    }
    NSURL * srcURL = [NSURL fileURLWithPath:srcPath];
    ExtAudioFileRef srcFile = NULL;
    if (ExtAudioFileOpenURL((__bridge CFURLRef)srcURL, &srcFile) != noErr || srcFile == NULL) {
        return nil;
    }
    AudioStreamBasicDescription clientFmt;
    memset(&clientFmt, 0, sizeof(clientFmt));
    clientFmt.mSampleRate = 48000.0;
    clientFmt.mFormatID = kAudioFormatLinearPCM;
    clientFmt.mFormatFlags = kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked;
    clientFmt.mBitsPerChannel = 16;
    clientFmt.mChannelsPerFrame = 2;
    clientFmt.mBytesPerFrame = 4;
    clientFmt.mFramesPerPacket = 1;
    clientFmt.mBytesPerPacket = 4;
    if (ExtAudioFileSetProperty(srcFile, kExtAudioFileProperty_ClientDataFormat, sizeof(clientFmt), &clientFmt) != noErr) {
        ExtAudioFileDispose(srcFile);
        return nil;
    }
    NSString * tmpPath = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"ghm_cov_%@.wav", [[NSUUID UUID] UUIDString]]];
    NSURL * dstURL = [NSURL fileURLWithPath:tmpPath];
    ExtAudioFileRef dstFile = NULL;
    if (ExtAudioFileCreateWithURL((__bridge CFURLRef)dstURL, kAudioFileWAVEType, &clientFmt, NULL, kAudioFileFlags_EraseFile, &dstFile) != noErr || dstFile == NULL) {
        ExtAudioFileDispose(srcFile);
        return nil;
    }
    const UInt32 chunkFrames = 8192;
    NSMutableData * buf = [NSMutableData dataWithLength:(NSUInteger)chunkFrames * clientFmt.mBytesPerFrame];
    UInt64 totalFramesWritten = 0;
    const UInt64 maxFrames = 78ULL * 48000ULL;
    BOOL ok = YES;
    while (totalFramesWritten < maxFrames) {
        UInt64 rem = maxFrames - totalFramesWritten;
        UInt32 framesToRead = (UInt32)(rem < chunkFrames ? rem : chunkFrames);
        AudioBufferList abl;
        abl.mNumberBuffers = 1;
        abl.mBuffers[0].mNumberChannels = 2;
        abl.mBuffers[0].mDataByteSize = framesToRead * clientFmt.mBytesPerFrame;
        abl.mBuffers[0].mData = [buf mutableBytes];
        UInt32 ioFrames = framesToRead;
        if (ExtAudioFileRead(srcFile, &ioFrames, &abl) != noErr) {
            ok = NO;
            break;
        }
        if (ioFrames == 0) {
            break;
        }
        if (ExtAudioFileWrite(dstFile, ioFrames, &abl) != noErr) {
            ok = NO;
            break;
        }
        totalFramesWritten += ioFrames;
    }
    ExtAudioFileDispose(dstFile);
    ExtAudioFileDispose(srcFile);
    if (!ok || totalFramesWritten == 0) {
        [[NSFileManager defaultManager] removeItemAtPath:tmpPath error:nil];
        return nil;
    }
    return tmpPath;
}
#endif

@implementation GhmAceStepRunner

+ (BOOL)isNativeAvailable {
#ifdef ACESTEP_NATIVE_AVAILABLE
    return YES;
#else
    return NO;
#endif
}

+ (uint64_t)availableMemoryBytes {
#if TARGET_OS_IOS
    return (uint64_t)os_proc_available_memory();
#else
    mach_port_t host = mach_host_self();
    vm_size_t pageSize = 0;
    if (host_page_size(host, &pageSize) != KERN_SUCCESS || pageSize == 0) {
        return 0;
    }
    vm_statistics64_data_t vmStat;
    mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
    if (host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&vmStat, &count) != KERN_SUCCESS) {
        return 0;
    }
    uint64_t availPages = (uint64_t)vmStat.free_count + (uint64_t)vmStat.inactive_count + (uint64_t)vmStat.speculative_count;
    return availPages * (uint64_t)pageSize;
#endif
}

+ (void)releaseCache {
#ifdef ACESTEP_NATIVE_AVAILABLE
    acestep_local_release_cache();
#endif
}

+ (NSDictionary<NSString *, id> *)probeBackend {
#ifdef ACESTEP_NATIVE_AVAILABLE
    AceStepBackendProbeInfo info;
    memset(&info, 0, sizeof(info));
    if (acestep_probe_backend(NULL, &info) == 0) {
        NSString * gpu = [NSString stringWithUTF8String:info.gpu_name] ?: @"";
        NSString * backend = [NSString stringWithUTF8String:info.backend_name] ?: @"CPU";
        return @{
            @"hasGpu": @(info.has_gpu),
            @"isIntegratedGpu": @(info.is_integrated_gpu),
            @"vulkanAvailable": @(info.vulkan_available),
            @"metalAvailable": @(info.metal_available),
            @"vramTotalBytes": @(info.vram_total_bytes),
            @"gpuName": gpu,
            @"backendName": backend.length > 0 ? backend : @"CPU",
        };
    }
#endif
    return @{};
}

+ (NSInteger)runWithConfig:(NSDictionary<NSString *, id> *)config
                  progress:(GhmAceStepProgressBlock _Nullable)progressBlock
              shouldCancel:(GhmAceStepCancelBlock _Nullable)cancelBlock
              errorMessage:(NSString * _Nullable * _Nullable)errorMessageOut {
#ifdef ACESTEP_NATIVE_AVAILABLE
    __attribute__((objc_precise_lifetime)) NSString * ditPath = ghm_str(config, @"ditPath", @"");
    __attribute__((objc_precise_lifetime)) NSString * tePath = ghm_str(config, @"textEncoderPath", @"");
    __attribute__((objc_precise_lifetime)) NSString * vaePath = ghm_str(config, @"vaePath", @"");
    __attribute__((objc_precise_lifetime)) NSString * srcPath = ghm_str(config, @"srcAudioPath", @"");
    NSString * transcodedWavPath = nil;
    if (srcPath.length > 0) {
        transcodedWavPath = ghm_convert_to_wav48k(srcPath);
        if (transcodedWavPath != nil) {
            srcPath = transcodedWavPath;
        }
    }
    __attribute__((objc_precise_lifetime)) NSString * effectiveSrcPath = srcPath;
    __attribute__((objc_precise_lifetime)) NSString * outPath = ghm_str(config, @"outWavPath", @"");
    __attribute__((objc_precise_lifetime)) NSString * caption = ghm_str(config, @"caption", @"");
    __attribute__((objc_precise_lifetime)) NSString * lyrics = ghm_str(config, @"lyrics", @"");
    __attribute__((objc_precise_lifetime)) NSString * vocalLang = ghm_str(config, @"vocalLanguage", @"vi");
    __attribute__((objc_precise_lifetime)) NSString * taskType = ghm_str(config, @"taskType", @"text2music");
    __attribute__((objc_precise_lifetime)) NSString * solver = ghm_str(config, @"solver", @"euler");
    __attribute__((objc_precise_lifetime)) NSString * deviceOverride = ghm_str(config, @"deviceOverride", @"");
    __attribute__((objc_precise_lifetime)) NSString * keyscale = ghm_str(config, @"keyscale", @"");
    __attribute__((objc_precise_lifetime)) NSString * timesignature = ghm_str(config, @"timesignature", @"");

    AceStepLocalRequest req;
    memset(&req, 0, sizeof(req));
    req.dit_path = [ditPath UTF8String];
    req.text_encoder_path = [tePath UTF8String];
    req.vae_path = [vaePath UTF8String];
    req.src_audio_path = effectiveSrcPath.length > 0 ? [effectiveSrcPath UTF8String] : NULL;
    req.out_wav_path = [outPath UTF8String];
    req.caption = [caption UTF8String];
    req.lyrics = [lyrics UTF8String];
    req.vocal_language = [vocalLang UTF8String];
    req.task_type = [taskType UTF8String];
    req.solver = [solver UTF8String];
    req.device_override = deviceOverride.length > 0 ? [deviceOverride UTF8String] : NULL;
    req.duration_sec = [config[@"durationSec"] respondsToSelector:@selector(doubleValue)] ? [config[@"durationSec"] doubleValue] : 30.0;
    req.inference_steps = [config[@"inferenceSteps"] respondsToSelector:@selector(intValue)] ? [config[@"inferenceSteps"] intValue] : 32;
    req.guidance_scale = [config[@"guidanceScale"] respondsToSelector:@selector(doubleValue)] ? [config[@"guidanceScale"] doubleValue] : 4.0;
    req.shift = [config[@"shift"] respondsToSelector:@selector(doubleValue)] ? [config[@"shift"] doubleValue] : 3.0;
    req.audio_cover_strength = [config[@"audioCoverStrength"] respondsToSelector:@selector(doubleValue)] ? [config[@"audioCoverStrength"] doubleValue] : 0.75;
    req.cover_noise_strength = [config[@"coverNoiseStrength"] respondsToSelector:@selector(doubleValue)] ? [config[@"coverNoiseStrength"] doubleValue] : 0.5;
    req.seed = [config[@"seed"] respondsToSelector:@selector(longLongValue)] ? [config[@"seed"] longLongValue] : -1;
    req.vae_chunk = [config[@"vaeChunk"] respondsToSelector:@selector(intValue)] ? [config[@"vaeChunk"] intValue] : 256;
    req.vae_overlap = [config[@"vaeOverlap"] respondsToSelector:@selector(intValue)] ? [config[@"vaeOverlap"] intValue] : 64;
    req.stream_layers = [config[@"streamLayers"] respondsToSelector:@selector(boolValue)] ? [config[@"streamLayers"] boolValue] : YES;
    req.stream_nocache = [config[@"streamNocache"] respondsToSelector:@selector(boolValue)] ? [config[@"streamNocache"] boolValue] : NO;
    req.use_flash_attention = [config[@"useFlashAttention"] respondsToSelector:@selector(boolValue)] ? [config[@"useFlashAttention"] boolValue] : YES;
    req.stream_group_size = [config[@"streamGroupSize"] respondsToSelector:@selector(intValue)] ? [config[@"streamGroupSize"] intValue] : 1;
    req.cfg_end_ratio = [config[@"cfgEndRatio"] respondsToSelector:@selector(doubleValue)] ? [config[@"cfgEndRatio"] doubleValue] : 1.0;
    req.keep_warm = [config[@"keepWarm"] respondsToSelector:@selector(boolValue)] ? [config[@"keepWarm"] boolValue] : NO;
    req.bpm = [config[@"bpm"] respondsToSelector:@selector(intValue)] ? [config[@"bpm"] intValue] : 0;
    req.keyscale = keyscale.length > 0 ? [keyscale UTF8String] : NULL;
    req.timesignature = timesignature.length > 0 ? [timesignature UTF8String] : NULL;
    req.allow_cpu_fallback = [config[@"allowCpuFallback"] respondsToSelector:@selector(boolValue)] ? [config[@"allowCpuFallback"] boolValue] : YES;

    GhmBridgeContext ctx;
    ctx.progressBlock = progressBlock;
    ctx.cancelBlock = cancelBlock;

    char errBuf[512];
    memset(errBuf, 0, sizeof(errBuf));

    int rc = acestep_local_run(&req, ghm_progress_trampoline, ghm_cancel_trampoline, &ctx, errBuf, (int)sizeof(errBuf));
    if (transcodedWavPath != nil) {
        [[NSFileManager defaultManager] removeItemAtPath:transcodedWavPath error:nil];
    }
    if (errorMessageOut && errBuf[0] != '\0') {
        *errorMessageOut = [NSString stringWithUTF8String:errBuf];
    }
    return (NSInteger)rc;
#else
    if (errorMessageOut) {
        *errorMessageOut = @"native engine unavailable";
    }
    return -100;
#endif
}

@end
