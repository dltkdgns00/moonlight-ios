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
#import "StreamManager.h"
#import "Connection.h"
#import "ConnectionCallbacks.h"
#import "KeyboardSupport.h"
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
#import "Utils.h"

#include <Limelight.h>
#include <math.h>

@interface ConsoleStreamHelper ()
+ (nullable UIWindow *)activeKeyWindow;
@end

@interface ConsoleHeadlessRenderView : UIView
- (CGSize)getVideoAreaSize;
@end

@implementation ConsoleHeadlessRenderView
- (CGSize)getVideoAreaSize {
    return self.bounds.size;
}
@end

@interface ConsoleHeadlessUnlockRunner : NSObject <ConnectionCallbacks>
@property (nonatomic, strong) StreamManager *streamManager;
@property (nonatomic, strong) NSOperationQueue *streamQueue;
@property (nonatomic, strong) UIView *hiddenRenderView;
@property (nonatomic, strong) NSTimer *timeoutTimer;
@property (nonatomic, strong) TemporaryHost *host;
@property (nonatomic, strong) DiscoveryManager *discoveryManager;
@property (nonatomic, copy) NSString *pin;
@property (nonatomic, copy, nullable) void (^statusHandler)(NSString *statusMessage);
@property (nonatomic, copy) void (^completion)(BOOL success, NSString * _Nullable errorMessage);
@property (nonatomic, assign) BOOL macroStarted;
@property (nonatomic, assign) BOOL finished;
@end

static ConsoleHeadlessUnlockRunner *sActiveUnlockRunner = nil;

@implementation ConsoleHeadlessUnlockRunner

- (void)startWithConfig:(StreamConfiguration *)config {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *targetWindow = [ConsoleStreamHelper activeKeyWindow];

        self.hiddenRenderView = [[ConsoleHeadlessRenderView alloc] initWithFrame:CGRectMake(0, 0, 1280, 720)];
        self.hiddenRenderView.alpha = 0.0;
        self.hiddenRenderView.userInteractionEnabled = NO;
        if (targetWindow != nil) {
            [targetWindow insertSubview:self.hiddenRenderView atIndex:0];
        }

        [self.discoveryManager pauseDiscoveryForHost:self.host];

        self.timeoutTimer = [NSTimer scheduledTimerWithTimeInterval:15.0
                                                             target:self
                                                           selector:@selector(handleConnectionTimeout)
                                                           userInfo:nil
                                                            repeats:NO];

        self.streamQueue = [[NSOperationQueue alloc] init];
        self.streamManager = [[StreamManager alloc] initWithConfig:config
                                                        renderView:self.hiddenRenderView
                                               connectionCallbacks:self];
        [self.streamQueue addOperation:self.streamManager];
    });
}

- (void)handleConnectionTimeout {
    if (self.macroStarted || self.finished) {
        return;
    }
    [self abortWithError:@"잠금 해제 연결 시간이 초과되었습니다. PC 상태를 확인해 주세요."];
}

- (void)abortWithError:(NSString *)message {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.finished) {
            return;
        }
        self.finished = YES;
        [self.timeoutTimer invalidate];
        self.timeoutTimer = nil;
        [self.streamManager stopStream];

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.85 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self.hiddenRenderView removeFromSuperview];
            self.hiddenRenderView = nil;
            [self.discoveryManager resumeDiscoveryForHost:self.host];
            void (^cb)(BOOL, NSString *) = self.completion;
            self.completion = nil;
            self.statusHandler = nil;
            sActiveUnlockRunner = nil;
            if (cb) {
                cb(NO, message);
            }
        });
    });
}

- (void)completeSuccess {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.finished) {
            return;
        }
        self.finished = YES;
        [self.timeoutTimer invalidate];
        self.timeoutTimer = nil;
        [self.hiddenRenderView removeFromSuperview];
        self.hiddenRenderView = nil;
        [self.discoveryManager resumeDiscoveryForHost:self.host];
        void (^cb)(BOOL, NSString *) = self.completion;
        self.completion = nil;
        self.statusHandler = nil;
        sActiveUnlockRunner = nil;
        if (cb) {
            cb(YES, nil);
        }
    });
}

- (void)sendKeyCode:(short)keyCode modifiers:(char)modifier modifierKeycode:(short)modifierKeycode {
    if (modifier != 0) {
        LiSendKeyboardEvent(modifierKeycode, KEY_ACTION_DOWN, modifier);
    }
    LiSendKeyboardEvent2(keyCode, KEY_ACTION_DOWN, modifier, SS_KBE_FLAG_NON_NORMALIZED);
    usleep(55 * 1000);
    LiSendKeyboardEvent2(keyCode, KEY_ACTION_UP, modifier, SS_KBE_FLAG_NON_NORMALIZED);
    if (modifier != 0) {
        LiSendKeyboardEvent(modifierKeycode, KEY_ACTION_UP, modifier);
    }
}

- (void)runPinMacro {
    NSString *pinCopy = [self.pin copy];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        // Let lock screen settle, then tap Space to reveal PIN field
        usleep(450 * 1000);
        [self sendKeyCode:0x20 modifiers:0 modifierKeycode:0];
        usleep(750 * 1000);

        for (NSUInteger i = 0; i < pinCopy.length; i++) {
            unichar ch = [pinCopy characterAtIndex:i];
            struct KeyEvent ev = [KeyboardSupport translateKeyEvent:ch withModifierFlags:0];
            if (ev.keycode != 0) {
                [self sendKeyCode:(short)ev.keycode modifiers:(char)ev.modifier modifierKeycode:(short)ev.modifierKeycode];
            } else {
                NSString *single = [pinCopy substringWithRange:NSMakeRange(i, 1)];
                const char *utf8 = [single UTF8String];
                if (utf8 != NULL) {
                    LiSendUtf8TextEvent(utf8, (int)strlen(utf8));
                }
            }
            usleep(45 * 1000);
        }

        usleep(150 * 1000);
        // Press Enter to submit PIN
        [self sendKeyCode:0x0D modifiers:0 modifierKeycode:0];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!self.finished && self.statusHandler) {
                self.statusHandler(@"Windows 데스크톱 전환 대기 중...");
            }
        });
        // Allow Windows LogonUI -> user desktop display mode restoration to settle
        usleep(4200 * 1000);

        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.finished) {
                return;
            }
            if (self.statusHandler) {
                self.statusHandler(@"데스크톱 세션 정리 중...");
            }
            [self.streamManager stopStream];

            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.95 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [ConsoleStreamHelper quitRunningAppForHost:self.host
                                          discoveryManager:self.discoveryManager
                                                completion:^(BOOL quitSuccess, NSString * _Nullable quitError) {
                    if (!quitSuccess) {
                        [self abortWithError:quitError ?: @"잠금 해제 후 Desktop 세션을 종료하지 못했습니다."];
                        return;
                    }
                    if (!self.finished && self.statusHandler) {
                        self.statusHandler(@"디스플레이 해상도 안정화 중...");
                    }
                    // Give Sunshine + display driver extra settle time so the next launch keeps full resolution
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        [self completeSuccess];
                    });
                }];
            });
        });
    });
}

#pragma mark - ConnectionCallbacks

- (void)connectionStarted {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.macroStarted || self.finished) {
            return;
        }
        self.macroStarted = YES;
        [self.timeoutTimer invalidate];
        self.timeoutTimer = nil;
        if (self.statusHandler) {
            self.statusHandler(@"PIN 입력 전송 중...");
        }
        [self runPinMacro];
    });
}

- (void)connectionTerminated:(int)errorCode {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.macroStarted || self.finished) {
            return;
        }
        [self abortWithError:[NSString stringWithFormat:@"잠금 해제 중 연결이 종료되었습니다 (코드: %d)", errorCode]];
    });
}

- (void)stageStarting:(const char *)stageName {}
- (void)stageComplete:(const char *)stageName {}

- (void)stageFailed:(const char *)stageName withError:(int)errorCode portTestFlags:(int)portTestFlags {
    NSString *stage = stageName != NULL ? [NSString stringWithUTF8String:stageName] : @"connect";
    [self abortWithError:[NSString stringWithFormat:@"잠금 해제 연결 실패 (%@: %d)", stage, errorCode]];
}

- (void)launchFailed:(NSString *)message {
    [self abortWithError:message ?: @"Desktop 세션 실행에 실패했습니다."];
}

- (void)rumble:(unsigned short)controllerNumber lowFreqMotor:(unsigned short)lowFreqMotor highFreqMotor:(unsigned short)highFreqMotor {}
- (void)connectionStatusUpdate:(int)status {}
- (void)setHdrMode:(bool)enabled {}
- (void)rumbleTriggers:(uint16_t)controllerNumber leftTrigger:(uint16_t)leftTrigger rightTrigger:(uint16_t)rightTrigger {}
- (void)setMotionEventState:(uint16_t)controllerNumber motionType:(uint8_t)motionType reportRateHz:(uint16_t)reportRateHz {}
- (void)setControllerLed:(uint16_t)controllerNumber r:(uint8_t)r g:(uint8_t)g b:(uint8_t)b {}
- (void)videoContentShown {}

@end

@implementation ConsoleStreamHelper

+ (nullable UIWindow *)activeKeyWindow {
    if (![NSThread isMainThread]) {
        return nil;
    }

    UIWindow *fallbackWindow = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) {
            continue;
        }
        UIWindowScene *windowScene = (UIWindowScene *)scene;
        if (windowScene.activationState == UISceneActivationStateForegroundActive) {
            for (UIWindow *window in windowScene.windows) {
                if (window.isKeyWindow) {
                    return window;
                }
            }
            if (windowScene.windows.firstObject != nil) {
                return windowScene.windows.firstObject;
            }
        } else if (fallbackWindow == nil) {
            fallbackWindow = windowScene.windows.firstObject;
        }
    }
    return fallbackWindow;
}

+ (StreamConfiguration *)buildStreamConfigurationForApp:(TemporaryApp *)app {
    StreamConfiguration *streamConfig = [[StreamConfiguration alloc] init];
    streamConfig.host = app.host.activeAddress;
    streamConfig.httpsPort = app.host.httpsPort;
    streamConfig.appID = app.id;
    streamConfig.appName = app.name;
    streamConfig.serverCert = app.host.serverCert;

    DataManager *dataMan = [[DataManager alloc] init];
    TemporarySettings *streamSettings = [dataMan getSettings];

    UIWindow *activeWindow = [self activeKeyWindow];
    UIScreen *screen = activeWindow.windowScene.screen ?: activeWindow.screen ?: [UIScreen mainScreen];

    streamConfig.frameRate = [streamSettings.framerate intValue];
    // Don't stream more FPS than the display can show
    if (streamConfig.frameRate > screen.maximumFramesPerSecond) {
        streamConfig.frameRate = (int)screen.maximumFramesPerSecond;
        Log(LOG_W, @"Clamping FPS to maximum refresh rate: %d", streamConfig.frameRate);
    }

    if (streamSettings.resolutionMode == RESOLUTION_MODE_FULL ||
        streamSettings.resolutionMode == RESOLUTION_MODE_SAFE_AREA) {
        // Match the display we're about to stream on
        CGSize displayResolution = [Utils getDisplayResolutionForWindow:activeWindow
                                                               safeArea:streamSettings.resolutionMode == RESOLUTION_MODE_SAFE_AREA];
        streamConfig.width = (int)displayResolution.width;
        streamConfig.height = (int)displayResolution.height;
        Log(LOG_I, @"Matching display resolution: %dx%d", streamConfig.width, streamConfig.height);
    } else {
        streamConfig.height = [streamSettings.height intValue];
        streamConfig.width = [streamSettings.width intValue];
    }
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
            if (VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1)) {
                streamConfig.supportedVideoFormats |= VIDEO_FORMAT_AV1_MAIN8;
            }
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

    // Add the AV1 Main10 format if AV1 and HDR are both enabled and supported
    if ((streamConfig.supportedVideoFormats & VIDEO_FORMAT_MASK_AV1) && streamSettings.enableHdr &&
        VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1) && (AVPlayer.availableHDRModes & AVPlayerHDRModeHDR10) != 0) {
        streamConfig.supportedVideoFormats |= VIDEO_FORMAT_AV1_MAIN10;
    }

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

+ (uint32_t)videoScalingModeForSettings:(TemporarySettings *)settings {
    return (uint32_t)settings.videoScalingMode;
}

+ (BOOL)supportsHardwareAV1 {
    return VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1);
}

+ (BOOL)supportsHardwareHEVC {
    return VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC);
}

+ (BOOL)supportsHDR10 {
    return VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC) &&
           ((AVPlayer.availableHDRModes & AVPlayerHDRModeHDR10) != 0);
}

+ (NSInteger)maximumDisplayFPS {
    UIWindow *activeWindow = [self activeKeyWindow];
    UIScreen *screen = activeWindow.windowScene.screen ?: activeWindow.screen ?: [UIScreen mainScreen];
    return screen.maximumFramesPerSecond;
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
        if (host.activeAddress.length == 0) {
            host.activeAddress = host.localAddress ?: host.externalAddress ?: host.address ?: host.ipv6Address;
        }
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

+ (void)unlockHost:(TemporaryHost *)host
           withPIN:(NSString *)pin
  discoveryManager:(DiscoveryManager *)discMan
     statusHandler:(void (^ _Nullable)(NSString *statusMessage))statusHandler
        completion:(void (^)(BOOL success, NSString * _Nullable errorMessage))completion {
    if (pin.length == 0) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(NO, @"저장된 Windows PIN이 없습니다.");
        });
        return;
    }
    if (sActiveUnlockRunner != nil) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(NO, @"이미 잠금 해제 작업이 진행 중입니다.");
        });
        return;
    }

    TemporaryApp *desktopApp = nil;
    for (TemporaryApp *candidate in host.appList) {
        if ([candidate.name.lowercaseString isEqualToString:@"desktop"]) {
            desktopApp = candidate;
            break;
        }
    }
    if (desktopApp == nil) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(NO, @"호스트에서 Desktop 앱을 찾을 수 없습니다. Sunshine 앱 목록을 확인해 주세요.");
        });
        return;
    }

    if (host.currentGame != nil &&
        ![host.currentGame isEqualToString:@"0"] &&
        ![host.currentGame isEqualToString:desktopApp.id]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(NO, @"현재 다른 게임이 실행 중입니다. 먼저 실행 중인 게임을 종료해 주세요.");
        });
        return;
    }

    StreamConfiguration *config = [ConsoleStreamHelper buildStreamConfigurationForApp:desktopApp];
    if (config == nil) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(NO, @"스트림 설정을 생성하지 못했습니다.");
        });
        return;
    }
    // Keep user's configured resolution/FPS/codec to avoid 800x400 fallback on next game launch;
    // only disable audio playback/pacing/controller passthrough for headless unlock.
    config.optimizeGameSettings = NO;
    config.playAudioOnPC = YES;
    config.useFramePacing = NO;
    config.swapABXYButtons = NO;
    config.multiController = NO;
    config.gamepadMask = 0;

    ConsoleHeadlessUnlockRunner *runner = [[ConsoleHeadlessUnlockRunner alloc] init];
    runner.host = host;
    runner.discoveryManager = discMan;
    runner.pin = pin;
    runner.statusHandler = statusHandler;
    runner.completion = completion;
    sActiveUnlockRunner = runner;

    if (statusHandler) {
        dispatch_async(dispatch_get_main_queue(), ^{
            statusHandler(@"PC 잠금 해제 연결 중...");
        });
    }
    [runner startWithConfig:config];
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
