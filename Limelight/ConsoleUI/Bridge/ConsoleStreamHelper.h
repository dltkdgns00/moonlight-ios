//
//  ConsoleStreamHelper.h
//  Moonlight
//
//  Objective-C helper bridging Limelight C/Obj-C streaming & network APIs to Swift ConsoleUI.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

@class TemporaryApp;
@class TemporaryHost;
@class TemporarySettings;
@class StreamConfiguration;
@class DiscoveryManager;

NS_ASSUME_NONNULL_BEGIN

@interface ConsoleStreamHelper : NSObject

+ (StreamConfiguration *)buildStreamConfigurationForApp:(TemporaryApp *)app;
+ (UIViewController *)makeStreamViewControllerWithConfig:(StreamConfiguration *)config;
+ (uint32_t)preferredCodecForSettings:(TemporarySettings *)settings;
+ (uint32_t)videoScalingModeForSettings:(TemporarySettings *)settings;

+ (BOOL)supportsHardwareAV1;
+ (BOOL)supportsHardwareHEVC;
+ (BOOL)supportsHDR10;
+ (NSInteger)maximumDisplayFPS;

+ (NSInteger)recommendedBitrateKbpsForWidth:(NSInteger)width
                                     height:(NSInteger)height
                                        fps:(NSInteger)fps;

+ (nullable UIImage *)decodeBoxArtForApp:(TemporaryApp *)app;

+ (void)fetchServerInfoForHost:(TemporaryHost *)host
              discoveryManager:(DiscoveryManager *)discMan
                    completion:(void (^)(BOOL success, NSString * _Nullable errorMessage))completion;

+ (void)fetchAppListForHost:(TemporaryHost *)host
           discoveryManager:(DiscoveryManager *)discMan
                 completion:(void (^)(BOOL success, NSSet<TemporaryApp *> * _Nullable apps, NSString * _Nullable errorMessage))completion;

+ (void)quitRunningAppForHost:(TemporaryHost *)host
             discoveryManager:(nullable DiscoveryManager *)discMan
                   completion:(void (^)(BOOL success, NSString * _Nullable errorMessage))completion;

+ (void)unlockHost:(TemporaryHost *)host
           withPIN:(NSString *)pin
  discoveryManager:(DiscoveryManager *)discMan
     statusHandler:(void (^ _Nullable)(NSString *statusMessage))statusHandler
        completion:(void (^)(BOOL success, NSString * _Nullable errorMessage))completion;

+ (void)runNetworkTestWithCompletion:(void (^)(BOOL blocked, BOOL inconclusive, NSString *message))completion;

@end

NS_ASSUME_NONNULL_END
