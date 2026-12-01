//
//  XPCClient.m
//  AltStore
//
//  Created by s s on 2025/7/20.
//  Copyright © 2025 SideStore. All rights reserved.
//
#include "XPCServer.h"
#import <objc/message.h>
#include "../LiveContainer/utils.h"
#include "../LiveContainer/LCSharedUtils.h"
@import UIKit;

@interface SideStoreClient(Swift)
- (void)performRefreshForRealWithIdentifier:(NSString*)identifier
                            mangledTypeName:(NSString*)mangledTypeName
                                     server:(id <RefreshServer> _Nonnull)server;

@end

static LiveProcessSideStoreHandler* handler = nil;
void installSideStoreHooks(void);

@implementation SideStoreClient

+ (SideStoreClient*)shared {
    static SideStoreClient* sharedClient = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sharedClient = [SideStoreClient new];
    });

    return sharedClient;
}

+ (void)load {
    if(!NSUserDefaults.isSideStore) return;
    
    installSideStoreHooks();
    
    if(!NSUserDefaults.isLiveProcess) return;
    
    handler = [PrivClass(LiveProcessSideStoreHandler) shared];
    installSideStoreNotificationHooks();
    handler.connection.exportedInterface = [NSXPCInterface interfaceWithProtocol:@protocol(RefreshClient)];
    handler.connection.exportedObject = SideStoreClient.shared;

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(appDidFinishLaunching:)
                                                 name:UIApplicationDidFinishLaunchingNotification
                                               object:nil];
}

// Implement the callback method
+ (void)appDidFinishLaunching:(NSNotification *)notification {
    NSDictionary *launchOptions = notification.userInfo;
    [handler.server finishedLaunching];
}

- (void) relaunchLC {
    [LCSharedUtils launchToGuestAppWithClassicMode:0];
}

- (void)refreshAllAppsWithIdentifier:(NSString*)identifier mangledTypeName:(NSString *)mangledTypeName {
    if(!handler) {
        return;
    }
    if ([identifier isEqualToString:@"BloomSignEngineV1"]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            Class bridge = NSClassFromString(@"BloomSignEngineV1");
            SEL execute = NSSelectorFromString(@"execute:progress:completion:");
            id<RefreshServer> server = handler.server;
            void (^progress)(double) = ^(double value) { [server updateProgress:value]; };
            void (^completion)(NSString *) = ^(NSString *error) { [server finish:error]; };
            if ([mangledTypeName isEqualToString:@"account-login"] || [mangledTypeName hasPrefix:@"certificate-file:"]) {
                SEL login = NSSelectorFromString(@"login:progress:prompt:completion:");
                if (!bridge || ![bridge respondsToSelector:login]) { completion(@"source-api-unavailable"); return; }
                void (^prompt)(NSString *, void (^)(NSString *)) = ^(NSString *request, void (^reply)(NSString *)) {
                    [server requestBloomSignAuthentication:request reply:reply];
                };
                ((void (*)(id, SEL, NSString *, void (^)(double), void (^)(NSString *, void (^)(NSString *)), void (^)(NSString *)))objc_msgSend)(bridge, login, mangledTypeName, progress, prompt, completion);
                return;
            }
            if (!bridge || ![bridge respondsToSelector:execute]) { completion(@"source-api-unavailable"); return; }
            ((void (*)(id, SEL, NSString *, void (^)(double), void (^)(NSString *)))objc_msgSend)(bridge, execute, mangledTypeName, progress, completion);
        });
        return;
    }
    [self performRefreshForRealWithIdentifier:identifier mangledTypeName:mangledTypeName server:handler.server];
}

@end
