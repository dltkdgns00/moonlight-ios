//
//  ConsoleStreamHelper.m
//  Moonlight
//
//  Objective-C helper bridging Limelight C/Obj-C streaming & network APIs to Swift ConsoleUI.
//

#import "ConsoleStreamHelper.h"

@import AVFoundation;
@import ImageIO;
@import VideoToolbox;

#import "TemporaryApp.h"
#import "TemporaryHost.h"
#import "TemporarySettings.h"
#import "StreamConfiguration.h"
#import "Connection.h"
#import "StreamFrameViewController.h"
#import "DataManager.h"
#import "ControllerSupport.h"
#import "DiscoveryManager.h"
#import "HttpManager.h"
#import "HttpRequest.h"
#import "HttpResponse.h"
#import "ServerInfoResponse.h"
#import "AppListResponse.h"
#import "ConnectionHelper.h"
#import "AppAssetManager.h"

#include <Limelight.h>
#include <math.h>

@implementation ConsoleStreamHelper

+ (StreamConfiguration *)buildStreamConfigurationForApp:(TemporaryApp *)app {
    StreamConfiguration *streamConfig = [[StreamConfiguration alloc] init];
    streamConfig.host = app.host.activeAddress;
    streamConfig.httpsPort = app.host.httpsPort;
    streamConfig.appID = app.id;
    streamConfig.appName = app.name;
    streamConfig.serverCert = app.host.serverCert;

    DataManager *dataMan = [[DataManager alloc] init];
    TemporarySettings *streamSettings = [dataMan getSettings];

    streamConfig.frameRate = [streamSettings.framerate intValue];
    if (@available(iOS 10.3, *)) {
        // Don't stream more FPS than the display can show
        if (streamConfig.frameRate > [UIScreen mainScreen].maximumFramesPerSecond) {
            streamConfig.frameRate = (int)[UIScreen mainScreen].maximumFramesPerSecond;
            Log(LOG_W, @"Clamping FPS to maximum refresh rate: %d", streamConfig.frameRate);
        }
    }

    streamConfig.height = [streamSettings.height intValue];
    streamConfig.width = [streamSettings.width intValue];
    streamConfig.bitRate = [streamSettings.bitrate intValue];
    streamConfig.optimizeGameSettings = streamSettings.optimizeGames;
    streamConfig.playAudioOnPC = streamSettings.playAudioOnPC;
    streamConfig.useFramePacing = streamSettings.useFramePacing;
    streamConfig.swapABXYButtons = streamSettings.swapABXYButtons;

    // multiController must be set before calling getConnectedGamepadMask
    streamConfig.multiController = streamSettings.multiController;
    streamConfig.gamepadMask = [ControllerSupport getConnectedGamepadMask:streamConfig];

    // Probe for supported channel configurations
    int physicalOutputChannels = (int)[AVAudioSession sharedInstance].maximumOutputNumberOfChannels;
    Log(LOG_I, @"Audio device supports %d channels", physicalOutputChannels);

    int numberOfChannels = MIN([streamSettings.audioConfig intValue], physicalOutputChannels);
    Log(LOG_I, @"Selected number of audio channels %d", numberOfChannels);
    if (numberOfChannels >= 8) {
        streamConfig.audioConfiguration = AUDIO_CONFIGURATION_71_SURROUND;
    }
    else if (numberOfChannels >= 6) {
        streamConfig.audioConfiguration = AUDIO_CONFIGURATION_51_SURROUND;
    }
    else {
        streamConfig.audioConfiguration = AUDIO_CONFIGURATION_STEREO;
    }

    streamConfig.serverCodecModeSupport = app.host.serverCodecModeSupport;

    switch (streamSettings.preferredCodec) {
        case CODEC_PREF_AV1:
#if defined(__IPHONE_16_0) || defined(__TVOS_16_0)
            if (VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1)) {
                streamConfig.supportedVideoFormats |= VIDEO_FORMAT_AV1_MAIN8;
            }
#endif
            // Fall-through

        case CODEC_PREF_AUTO:
        case CODEC_PREF_HEVC:
            if (VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC)) {
                streamConfig.supportedVideoFormats |= VIDEO_FORMAT_H265;
            }
            // Fall-through

        case CODEC_PREF_H264:
            streamConfig.supportedVideoFormats |= VIDEO_FORMAT_H264;
            break;
    }

    // HEVC is supported if the user wants it (or it's required by the chosen resolution) and the SoC supports it
    if ((streamConfig.width > 4096 || streamConfig.height > 4096 || streamSettings.enableHdr) && VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC)) {
        streamConfig.supportedVideoFormats |= VIDEO_FORMAT_H265;

        // HEVC Main10 is supported if the user wants it and the display supports it
        if (streamSettings.enableHdr && (AVPlayer.availableHDRModes & AVPlayerHDRModeHDR10) != 0) {
            streamConfig.supportedVideoFormats |= VIDEO_FORMAT_H265_MAIN10;
        }
    }

#if defined(__IPHONE_16_0) || defined(__TVOS_16_0)
    // Add the AV1 Main10 format if AV1 and HDR are both enabled and supported
    if ((streamConfig.supportedVideoFormats & VIDEO_FORMAT_MASK_AV1) && streamSettings.enableHdr &&
        VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1) && (AVPlayer.availableHDRModes & AVPlayerHDRModeHDR10) != 0) {
        streamConfig.supportedVideoFormats |= VIDEO_FORMAT_AV1_MAIN10;
    }
#endif

    return streamConfig;
}

+ (UIViewController *)makeStreamViewControllerWithConfig:(StreamConfiguration *)config {
    StreamFrameViewController *streamVC = [[StreamFrameViewController alloc] init];
    streamVC.streamConfig = config;
    return streamVC;
}

+ (uint32_t)preferredCodecForSettings:(TemporarySettings *)settings {
    return (uint32_t)settings.preferredCodec;
}

+ (BOOL)supportsHardwareAV1 {
#if defined(__IPHONE_16_0) || defined(__TVOS_16_0)
    return VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1);
#else
    return NO;
#endif
}

+ (BOOL)supportsHardwareHEVC {
    return VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC);
}

+ (BOOL)supportsHDR10 {
    return VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC) &&
           ((AVPlayer.availableHDRModes & AVPlayerHDRModeHDR10) != 0);
}

+ (NSInteger)maximumDisplayFPS {
    if (@available(iOS 10.3, *)) {
        return [UIScreen mainScreen].maximumFramesPerSecond;
    }
    return 60;
}

+ (NSInteger)recommendedBitrateKbpsForWidth:(NSInteger)width
                                     height:(NSInteger)height
                                        fps:(NSInteger)fps {
    float frameRateFactor = (fps <= 60 ? fps : (sqrtf(fps / 60.f) * 60.f)) / 30.f;

    struct {
        NSInteger pixels;
        int factor;
    } resTable[] = {
        { 640 * 360, 1 },
        { 854 * 480, 2 },
        { 1280 * 720, 5 },
        { 1920 * 1080, 10 },
        { 2560 * 1440, 20 },
        { 3840 * 2160, 40 },
        { -1, -1 }
    };

    float resolutionFactor = 10.f;
    NSInteger pixels = width * height;
    for (int i = 0;; i++) {
        if (pixels == resTable[i].pixels) {
            resolutionFactor = resTable[i].factor;
            break;
        }
        else if (pixels < resTable[i].pixels) {
            if (i == 0) {
                resolutionFactor = resTable[i].factor;
            }
            else {
                resolutionFactor = ((float)(pixels - resTable[i-1].pixels) / (resTable[i].pixels - resTable[i-1].pixels)) * (resTable[i].factor - resTable[i-1].factor) + resTable[i-1].factor;
            }
            break;
        }
        else if (resTable[i].pixels == -1) {
            resolutionFactor = resTable[i-1].factor;
            break;
        }
    }

    NSInteger defaultBitrate = (NSInteger)round(resolutionFactor * frameRateFactor) * 1000;
    return MIN(defaultBitrate, 100000);
}

+ (nullable UIImage *)decodeBoxArtForApp:(TemporaryApp *)app {
    NSString *path = [AppAssetManager boxArtPathForApp:app];
    NSData *imageData = [NSData dataWithContentsOfFile:path];
    if (imageData == nil) {
        return nil;
    }

    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)imageData, NULL);
    if (source == NULL) {
        return nil;
    }

    CGImageRef cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil);
    if (cgImage == NULL) {
        CFRelease(source);
        return nil;
    }

    size_t width = CGImageGetWidth(cgImage);
    size_t height = CGImageGetHeight(cgImage);
    if (width == 0 || height == 0) {
        CGImageRelease(cgImage);
        CFRelease(source);
        return nil;
    }

    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    CGContextRef imageContext = CGBitmapContextCreate(NULL, width, height, 8, width * 4, colorSpace,
                                                      (uint32_t)kCGImageAlphaPremultipliedFirst | (uint32_t)kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(colorSpace);

    if (imageContext == NULL) {
        CGImageRelease(cgImage);
        CFRelease(source);
        return nil;
    }

    CGContextDrawImage(imageContext, CGRectMake(0, 0, width, height), cgImage);

    CGImageRef outputImage = CGBitmapContextCreateImage(imageContext);
    UIImage *boxArt = outputImage != NULL ? [UIImage imageWithCGImage:outputImage] : nil;

    if (outputImage != NULL) {
        CGImageRelease(outputImage);
    }
    CGContextRelease(imageContext);
    CGImageRelease(cgImage);
    CFRelease(source);

    return boxArt;
}

+ (void)fetchServerInfoForHost:(TemporaryHost *)host
              discoveryManager:(DiscoveryManager *)discMan
                    completion:(void (^)(BOOL success, NSString * _Nullable errorMessage))completion {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        HttpManager *hMan = [[HttpManager alloc] initWithHost:host];
        ServerInfoResponse *serverInfoResp = [[ServerInfoResponse alloc] init];

        [discMan pauseDiscoveryForHost:host];
        [hMan executeRequestSynchronously:[HttpRequest requestForResponse:serverInfoResp
                                                           withUrlRequest:[hMan newServerInfoRequest:false]
                                                            fallbackError:401
                                                          fallbackRequest:[hMan newHttpServerInfoRequest]]];
        [discMan resumeDiscoveryForHost:host];

        if (![serverInfoResp isStatusOk]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(NO, serverInfoResp.statusMessage ?: @"Failed to connect to host.");
            });
        } else {
            [serverInfoResp populateHost:host];
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(YES, nil);
            });
        }
    });
}

+ (void)fetchAppListForHost:(TemporaryHost *)host
           discoveryManager:(DiscoveryManager *)discMan
                 completion:(void (^)(BOOL success, NSSet<TemporaryApp *> * _Nullable apps, NSString * _Nullable errorMessage))completion {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        [discMan pauseDiscoveryForHost:host];
        AppListResponse *appListResp = [ConnectionHelper getAppListForHost:host];
        [discMan resumeDiscoveryForHost:host];

        NSSet *apps = [appListResp getAppList];
        if (![appListResp isStatusOk] || apps == nil) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(NO, nil, appListResp.statusMessage ?: @"Failed to retrieve app list.");
            });
        } else {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(YES, apps, nil);
            });
        }
    });
}

+ (void)quitRunningAppForHost:(TemporaryHost *)host
             discoveryManager:(DiscoveryManager *)discMan
                   completion:(void (^)(BOOL success, NSString * _Nullable errorMessage))completion {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        HttpManager *hMan = [[HttpManager alloc] initWithHost:host];
        HttpResponse *quitResponse = [[HttpResponse alloc] init];
        HttpRequest *quitRequest = [HttpRequest requestForResponse:quitResponse withUrlRequest:[hMan newQuitAppRequest]];

        [discMan pauseDiscoveryForHost:host];
        [hMan executeRequestSynchronously:quitRequest];
        if (quitResponse.statusCode == 200) {
            ServerInfoResponse *serverInfoResp = [[ServerInfoResponse alloc] init];
            [hMan executeRequestSynchronously:[HttpRequest requestForResponse:serverInfoResp
                                                               withUrlRequest:[hMan newServerInfoRequest:false]
                                                                fallbackError:401
                                                              fallbackRequest:[hMan newHttpServerInfoRequest]]];
            if (![serverInfoResp isStatusOk] || [[serverInfoResp getStringTag:@"state"] hasSuffix:@"_SERVER_BUSY"]) {
                quitResponse.statusCode = 599;
            } else if ([serverInfoResp isStatusOk]) {
                [serverInfoResp populateHost:host];
            }
        }
        [discMan resumeDiscoveryForHost:host];

        if (quitResponse.statusCode != 200) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(NO, @"실행 중인 앱을 종료하지 못했습니다. 다른 기기에서 실행한 경우 해당 기기에서 종료해야 합니다.");
            });
        } else {
            host.currentGame = @"0";
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(YES, nil);
            });
        }
    });
}

+ (void)runNetworkTestWithCompletion:(void (^)(BOOL blocked, BOOL inconclusive, NSString *message))completion {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        unsigned int portTestResult = LiTestClientConnectivity(CONN_TEST_SERVER, 443, ML_PORT_FLAG_ALL);
        BOOL blocked = NO;
        BOOL inconclusive = NO;
        NSString *message;

        if (portTestResult == 0) {
            message = @"현재 네트워크는 Moonlight 스트리밍 포트를 차단하지 않습니다. 그래도 연결이 안 되면 PC 방화벽 설정을 확인해 주세요.";
        }
        else if (portTestResult == ML_TEST_RESULT_INCONCLUSIVE) {
            inconclusive = YES;
            message = @"연결 테스트 서버에 도달할 수 없어 진단을 완료하지 못했습니다. 인터넷 연결을 확인한 뒤 다시 시도해 주세요.";
        }
        else {
            blocked = YES;
            char blockedPorts[512];
            LiStringifyPortFlags(portTestResult, "\n", blockedPorts, sizeof(blockedPorts));
            message = [NSString stringWithFormat:@"현재 네트워크가 일부 스트리밍 포트를 차단하고 있습니다.\n\n차단된 포트:\n%s", blockedPorts];
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            completion(blocked, inconclusive, message);
        });
    });
}

@end
