#include <math.h>
//
//  AppSceneView.m
//  LiveContainer
//
//  Created by s s on 2025/5/17.
//
#import "AppSceneViewController.h"
#import "DecoratedAppSceneViewController.h"
#import "LiveContainerSwiftUI-Swift.h"
#import "../LiveContainerSwiftUI/Utilities/LCUtils.h"
#import "PiPManager.h"
#import "Localization.h"
#import "LCSharedUtils.h"
#import "../LiveContainer/Tweaks/ContainerGuard/CGFolders.h"
#import "../LiveContainer/Tweaks/ContainerGuard/ContainerGuard.h"
#import "utils.h"
#import "UIKitPrivate+MultitaskSupport.h"

@interface AppSceneViewController()
@property int resizeDebounceToken;
@property CFTimeInterval lastResizeRequestTime;
@property CGPoint normalizedOrigin;
@property bool isNativeWindow;
@property(nonatomic, copy) NSString *nikaidoSession;
@property(nonatomic, copy) NSString *nikaidoProfileKey;
@property CGSize lastReportedGuestViewSize;
@property NSUUID* identifier;
@end

@interface AppSceneViewController()
@property(nonatomic,strong) UIView *bloomBoxStartupCover;
@property(nonatomic) UIWindowScene *hostScene;
@property(nonatomic) NSString *sceneID;
@property(nonatomic) NSExtension* extension;
@property(nonatomic) bool isAppTerminationCleanUpCalled;
@end

@implementation AppSceneViewController

// Strong container keys, weak view controllers. Never keep a closed guest
// alive simply because a launcher has a saved Android shortcut.
+ (NSMapTable<NSString *, AppSceneViewController *> *)bloomBoxActiveGuestScenes {
    static NSMapTable<NSString *, AppSceneViewController *> *scenes;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        scenes = [NSMapTable strongToWeakObjectsMapTable];
    });
    return scenes;
}

+ (BOOL)bloomBoxSendURL:(NSString *)urlString toContainer:(NSString *)dataUUID {
    if (![NSThread isMainThread] || !urlString.length || !dataUUID.length) return NO;
    NSURL *link = [NSURL URLWithString:urlString];
    if (!link.scheme.length) return NO;
    AppSceneViewController *target = [[self bloomBoxActiveGuestScenes] objectForKey:dataUUID];
    if (!target || !target.isAppRunning || !target.presenter || !target.presenter.scene) return NO;
    [target openURLScheme:urlString];
    return YES;
}

+ (NSMutableDictionary<NSString *, NSString *> *)bloomBoxPendingStartupTitles {
    static NSMutableDictionary<NSString *, NSString *> *titles;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ titles = [NSMutableDictionary dictionary]; });
    return titles;
}

+ (void)bloomBoxBeginStartupForContainer:(NSString *)dataUUID title:(NSString *)title {
    if (![NSThread isMainThread] || !dataUUID.length) return;
    [self bloomBoxPendingStartupTitles][dataUUID] = title.length ? title : @"Husk";
    AppSceneViewController *target = [[self bloomBoxActiveGuestScenes] objectForKey:dataUUID];
    if (target) [target bloomBoxShowStartupCover:title];
}

+ (void)bloomBoxEndStartupForContainer:(NSString *)dataUUID {
    if (![NSThread isMainThread] || !dataUUID.length) return;
    [[self bloomBoxPendingStartupTitles] removeObjectForKey:dataUUID];
    AppSceneViewController *target = [[self bloomBoxActiveGuestScenes] objectForKey:dataUUID];
    [target bloomBoxHideStartupCover];
}

- (void)bloomBoxHideStartupCover {
    [self.bloomBoxStartupCover removeFromSuperview];
    self.bloomBoxStartupCover = nil;
}

- (void)bloomBoxShowStartupCover:(NSString *)title {
    [self bloomBoxHideStartupCover];
    UIView *cover = [[UIView alloc] initWithFrame:self.view.bounds];
    cover.backgroundColor = [UIColor colorWithRed:0.055 green:0.044 blue:0.11 alpha:1];
    cover.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    BOOL english = [[NSLocale preferredLanguages].firstObject.lowercaseString hasPrefix:@"en"];
    UILabel *brand = [[UILabel alloc] init];
    brand.text = @"BLOOMBOX  ✦  HUSK";
    brand.textColor = [UIColor colorWithRed:0.75 green:0.6 blue:1 alpha:1];
    brand.font = [UIFont systemFontOfSize:15 weight:UIFontWeightBold];
    UILabel *name = [[UILabel alloc] init];
    name.text = english ? [NSString stringWithFormat:@"Starting %@", title ?: @"Android"]
                        : [NSString stringWithFormat:@"Iniciando %@", title ?: @"Android"];
    name.numberOfLines = 2;
    name.textAlignment = NSTextAlignmentCenter;
    name.textColor = UIColor.whiteColor;
    name.font = [UIFont systemFontOfSize:23 weight:UIFontWeightBold];
    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    spinner.color = [UIColor colorWithRed:0.75 green:0.6 blue:1 alpha:1];
    [spinner startAnimating];
    UILabel *detail = [[UILabel alloc] init];
    detail.text = english ? @"Preparing game and JIT…" : @"Preparando juego y JIT…";
    detail.textColor = [UIColor colorWithWhite:0.78 alpha:1];
    detail.textAlignment = NSTextAlignmentCenter;
    detail.font = [UIFont systemFontOfSize:14];
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[brand, name, spinner, detail]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 18;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [cover addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.centerXAnchor constraintEqualToAnchor:cover.centerXAnchor],
        [stack.centerYAnchor constraintEqualToAnchor:cover.centerYAnchor],
        [stack.widthAnchor constraintLessThanOrEqualToAnchor:cover.widthAnchor multiplier:0.87]
    ]];
    [self.view addSubview:cover];
    [self.view bringSubviewToFront:cover];
    self.bloomBoxStartupCover = cover;
}


- (instancetype)initWithBundleId:(NSString*)bundleId dataUUID:(NSString*)dataUUID delegate:(id<AppSceneViewControllerDelegate>)delegate {
    self = [super initWithNibName:nil bundle:nil];
    self.delegate = delegate;
    self.dataUUID = dataUUID;
    self.bundleId = bundleId;
    self.scaleRatio = 1.0;
    self.isAppTerminationCleanUpCalled = false;
    self.isNativeWindow = [NSUserDefaults.lcSharedDefaults integerForKey:@"LCMultitaskMode" ] == 1;
    
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        UIKitFixesInit();
    });
    
    // init extension
    NSError* error = nil;
    _extension = [NSExtension extensionWithIdentifier:LCUtils.liveProcessBundleIdentifier error:&error];
    if(error) {
        [delegate appSceneVC:self didInitializeWithError:error];
        return nil;
    }
    _extension.preferredLanguages = @[];
    
    NSExtensionItem *item = [NSExtensionItem new];
    NSMutableArray* bookmarks = [NSMutableArray array];
    NSMutableDictionary *userInfo = @{
        @"hostUrlScheme": NSUserDefaults.lcAppUrlScheme,
        @"selected": _bundleId,
        @"selectedContainer": _dataUUID,
        @"bookmarks": bookmarks,
        @"lcHomePath": NSHomeDirectory(),
    }.mutableCopy;
    
    NSDictionary *inspection = [NSUserDefaults.standardUserDefaults dictionaryForKey:@"BloomBoxInspectorPendingV1"];
    NSString *session = inspection[@"id"];
    if ([inspection[@"selected"] isEqualToString:_bundleId] &&
        [inspection[@"shared"] boolValue] &&
        fabs([NSDate date].timeIntervalSince1970 - [inspection[@"time"] doubleValue]) < 300 &&
        [session isKindOfClass:NSString.class] && session.length == 36 &&
        [[NSUUID alloc] initWithUUIDString:session]) {
        userInfo[@"bloomBoxInspectorSession"] = session;
        [NSUserDefaults.standardUserDefaults removeObjectForKey:@"BloomBoxInspectorPendingV1"];
    }
    NSString* launchAppUrlScheme = [NSUserDefaults.standardUserDefaults stringForKey:@"launchAppUrlScheme"];
    [NSUserDefaults.lcUserDefaults removeObjectForKey:@"launchAppUrlScheme"];
    if(launchAppUrlScheme) {
        [userInfo setValue:launchAppUrlScheme forKey:@"launchAppUrlScheme"];
    }
    
    NSURL *docURL = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].lastObject;
    // Private guests require access to their own bundle and data from the
    // LiveProcess extension. Do not silently widen this to all Documents.
    bool isSharedApp = false;
    NSBundle *guestBundle = [LCSharedUtils findBundleWithBundleId:bundleId isSharedAppOut:&isSharedApp];
    self.nikaidoSession = NSUUID.UUID.UUIDString;
    NSDictionary *guestInfo = guestBundle ? [NSDictionary dictionaryWithContentsOfURL:[guestBundle.bundleURL URLByAppendingPathComponent:@"LCAppInfo.plist"]] : nil;
    NSString *originalID = guestInfo[@"LCOrignalBundleIdentifier"];
    self.nikaidoProfileKey = ([guestInfo[@"doUseLCBundleId"] boolValue] && originalID.length) ? originalID : (guestBundle.bundleIdentifier ?: bundleId);
    // The GameController foreground owner changes when LiveProcess starts.
    // Transfer only the selected, validated Nikaido effects to that process.
    NSDictionary *guestEffects = [BloomBoxNikaidoRuntime guestSnapshotForKey:self.nikaidoProfileKey];
    if (guestEffects.count) userInfo[@"bloomBoxNikaidoGuestV1"] = guestEffects;
    userInfo[@"privateGuest"] = @(!isSharedApp);
    if (!isSharedApp) {
        if (!guestBundle || !docURL || !dataUUID.length) {
            NSError *permissionError = [NSError errorWithDomain:@"BloomBox.LiveProcess"
                code:101 userInfo:@{NSLocalizedDescriptionKey:
                    @"No se encontró el paquete o contenedor privado de la app. Revisa su instalación y el perfil de datos."}];
            [delegate appSceneVC:self didInitializeWithError:permissionError];
            return nil;
        }
        NSError *bookmarkError = nil;
        BOOL allowAllPrivateData = [NSUserDefaults.standardUserDefaults boolForKey:@"LCSharePrivateDataWithLiveProcess"];
        if (allowAllPrivateData) {
            NSData *bookmark = [docURL bookmarkDataWithOptions:(1<<11)
                includingResourceValuesForKeys:nil relativeToURL:nil error:&bookmarkError];
            if (bookmark) [bookmarks addObject:bookmark];
        } else {
            NSURL *dataURL = [docURL URLByAppendingPathComponent:[NSString stringWithFormat:@"Data/Application/%@", dataUUID]];
            NSURL *tweaksURL = [docURL URLByAppendingPathComponent:@"Tweaks"];
            // Bookmark creation requires the target path to exist.
            [NSFileManager.defaultManager createDirectoryAtURL:dataURL
                withIntermediateDirectories:YES attributes:nil error:nil];
            [NSFileManager.defaultManager createDirectoryAtURL:tweaksURL
                withIntermediateDirectories:YES attributes:nil error:nil];
            for (NSURL *target in @[guestBundle.bundleURL, dataURL, tweaksURL]) {
                NSData *bookmark = [target bookmarkDataWithOptions:(1<<11)
                    includingResourceValuesForKeys:nil relativeToURL:nil error:&bookmarkError];
                if (!bookmark) break;
                [bookmarks addObject:bookmark];
            }
        }
        NSUInteger expectedCount = allowAllPrivateData ? 1 : 3;
        if (bookmarks.count != expectedCount) {
            NSError *permissionError = [NSError errorWithDomain:@"BloomBox.LiveProcess"
                code:102 userInfo:@{NSLocalizedDescriptionKey:
                    [NSString stringWithFormat:@"No se pudieron compartir los archivos privados con LiveProcess (%@). Revisa la app, su contenedor y el acceso a Archivos.",
                        bookmarkError.localizedDescription ?: @"bookmark no disponible"]}];
            [delegate appSceneVC:self didInitializeWithError:permissionError];
            return nil;
        }
    }
    // Add optional, individually scoped folders after checking the required
    // bookmarks. Never request the Documents root for a folder permission.
    NSString *grantKey = CGFolderKey(self.nikaidoProfileKey, dataUUID);
    if (grantKey && docURL && ![bundleId isEqualToString:@"builtinSideStore"]) {
        NSDictionary *selected = CGValidFolders(docURL.path, [NSUserDefaults.standardUserDefaults dictionaryForKey:grantKey]);
        if (selected.count) {
            NSString *root = isSharedApp ? [LCSharedUtils.appGroupPath.path stringByAppendingPathComponent:@"LiveContainer"] : docURL.path;
            NSString *dataPath = [[root stringByAppendingPathComponent:@"Data/Application"] stringByAppendingPathComponent:dataUUID];
            NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:[dataPath stringByAppendingPathComponent:@"LCContainerInfo.plist"]];
            NSMutableDictionary *approved = [NSMutableDictionary dictionary];
            if (info && CGEnabled(info)) {
                for (NSString *name in selected) {
                    NSString *path = CGFolderTarget(docURL.path, name);
                    if (!path) continue;
                    NSURL *url = [NSURL fileURLWithPath:path isDirectory:YES];
                    NSData *token = [url bookmarkDataWithOptions:(1<<11) includingResourceValuesForKeys:nil relativeToURL:nil error:nil];
                    if (!token) continue;
                    approved[name] = @{@"mode":selected[name], @"token":token};
                }
            }
            if (approved.count) userInfo[@"CGFolders"] = approved;
        }
    }
    item.userInfo = userInfo;
    
    __weak typeof(self) weakSelf = self;
    [_extension setRequestCancellationBlock:^(NSUUID *uuid, NSError *error) {
        [weakSelf appTerminationCleanUp];
        [weakSelf.delegate appSceneVC:weakSelf didInitializeWithError:error];
    }];
    [_extension setRequestInterruptionBlock:^(NSUUID *uuid) {
        [weakSelf appTerminationCleanUp];
    }];
    [_extension beginExtensionRequestWithInputItems:@[item] completion:^(NSUUID *identifier) {
        if(identifier) {
            [MultitaskManager registerMultitaskContainerWithContainer:self.dataUUID];
            self.identifier = identifier;
            self.pid = [self.extension pidForRequestIdentifier:self.identifier];
            [delegate appSceneVC:self didInitializeWithError:nil];
            dispatch_async(dispatch_get_main_queue(), ^{
                [self setUpAppPresenter];
            });
        } else {
            NSError* error = [NSError errorWithDomain:@"LiveProcess" code:2 userInfo:@{NSLocalizedDescriptionKey: @"Failed to start app. Child process has unexpectedly crashed"}];
            [delegate appSceneVC:self didInitializeWithError:error];
        }
    }];
    
    return self;
}

- (void)setUpAppPresenter {
    RBSProcessPredicate* predicate = [PrivClass(RBSProcessPredicate) predicateMatchingIdentifier:@(self.pid)];
    FBProcessManager *manager = [PrivClass(FBProcessManager) sharedInstance];
    // At this point, the process is spawned and we're ready to create a scene to render in our app
    RBSProcessHandle* processHandle = [PrivClass(RBSProcessHandle) handleForPredicate:predicate error:nil];
    [manager registerProcessForAuditToken:processHandle.auditToken];
    UIApplicationSceneSpecification *specification = [UIApplicationSceneSpecification specification];
    
    void (^updateSceneSettings)(id) = ^void(UIMutableApplicationSceneSettings *settings) {
        settings.canShowAlerts = YES;
        settings.cornerRadiusConfiguration = [[PrivClass(BSCornerRadiusConfiguration) alloc] initWithTopLeft:self.view.layer.cornerRadius bottomLeft:self.view.layer.cornerRadius bottomRight:self.view.layer.cornerRadius topRight:self.view.layer.cornerRadius];
        settings.displayConfiguration = UIScreen.mainScreen.displayConfiguration;
        settings.foreground = YES;
        //settings.interruptionPolicy = 2; // reconnect
        settings.level = 1;
        settings.persistenceIdentifier = self.dataUUID;
        settings.statusBarDisabled = !self.isNativeWindow;
        //settings.previewMaximumSize =
        //settings.deviceOrientationEventsEnabled = YES;
        if(!self.usesHostingControllerAPI) {
            settings.safeAreaInsetsPortrait = self.view.safeAreaInsets;
        }
    };
    void (^updateSceneClientSettings)(id) = ^void(UIMutableApplicationSceneClientSettings *clientSettings) {
        // Use the host's actual orientation after its per-app geometry request.
        // Previously every guest scene was born in portrait, even with a
        // landscape-only guest and a landscape host (squashed Vulkan surfaces).
        UIInterfaceOrientation initialOrientation = self.view.window.windowScene.interfaceOrientation;
        if (initialOrientation == UIInterfaceOrientationUnknown) {
            initialOrientation = UIApplication.sharedApplication.statusBarOrientation;
        }
        clientSettings.interfaceOrientation = initialOrientation == UIInterfaceOrientationUnknown
            ? UIInterfaceOrientationPortrait : initialOrientation;
        clientSettings.statusBarStyle = 0;
    };

    if (@available(iOS 18.0, *)) {
        // Use new API for iOS 18+. While some of these APIs are available since 17.0, we're only interested in fixing event deferring issue
        _UISceneHostingControllerAdvancedConfiguration *config = [[_UISceneHostingControllerAdvancedConfiguration alloc] initWithProcessIdentity:processHandle.identity];
        config.sceneSpecification = specification;
        if (@available(iOS 27.0, *)) {} else {
            // on 27 manually adding this is not need, also setAdditionalExtensions: doesn't exist for some reason
            config.additionalExtensions = [NSOrderedSet orderedSetWithArray:@[
                PrivClass(_UISceneHostingEventDeferringExtension),
            ]];
        }
        self.hostingController = [[_UISceneHostingController alloc] initWithAdvancedConfiguration:config];
        /// !! do NOT use self.hostingController.sceneView here as it breaks keyboard focus on iOS 26 below. I have no idea why this happens even though both return the same object. Maybe sceneView didn't initialize its ViewController properly?
        self.contentView = self.hostingController.sceneViewController.view;
        self.contentView.clipsToBounds = NO;
        // _scenePresenter was a property in 26, but made only ivar in 27
        self.presenter = [self.contentView valueForKey:@"_scenePresenter"];
        self.sceneID = self.presenter.identifier;
        FBScene *scene = self.presenter.scene;
        [scene configureParameters:^(FBSMutableSceneParameters *parameters) {
            [parameters updateSettingsWithBlock:updateSceneSettings];
            [parameters updateClientSettingsWithBlock:updateSceneClientSettings];
        }];
        
        /// Fix keyboard focus by setting up event deferring extension. Previously we worked around it by changing identifier, but that broke other things
        _UISceneEventDeferringHostComponent *deferringComponent = self.hostingController._eventDeferringComponent;
        NSAssert(deferringComponent, @"Unexpectedly nil _UISceneEventDeferringHostComponent");
        if (@available(iOS 27.0, *)) { // _UIKeyboardArbiterUsesDeferringGraph()
            /// UIKitCore`__85-[_UIRemoteViewControllerSceneHostingImpl _viewServiceHostSessionDidConnectToClient:]_block_invoke
            /// iOS 27 requires setting up _UISceneEventDeferringHostComponent for keyboard focus to work
            
            /// Replicate these methods since they are made private
            /// -[_UISceneEventDeferringHostComponent setFirstResponderTrackingSelectionPath:]:
            [deferringComponent setValue:self forKey:@"_firstResponderTrackingSelectionPath"];
            // if (!deferringComponent->_flags.clientIsInChain) return;
            /// -[_UISceneEventDeferringHostComponent becomeFirstResponderIfNecessary]:
            // if (deferringComponent->_flags.maintainHostFirstResponderWhenClientWantsKeyboard)
            
            deferringComponent.grantBehavior = 2;
            deferringComponent.selectionRequestBehavior = 2;
        }
        /// UIKitCore`-[_UISceneHostingController createSceneWithConfiguration:]
        /// Lower iOS uses _UISceneHostingEventDeferringExtension, no further setup needed
        
        // Now it's time to get the initial settings from decorated VC
        [self.delegate appSceneVCWillActivateScene:self];
        [self addChildViewController:self.hostingController.sceneViewController];
        
        // For new API, let FBSSceneObserver send host scene events instead of NSExtensionContext
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center removeObserver:self.extension name:UIApplicationDidBecomeActiveNotification object:UIApp];
        [center removeObserver:self.extension name:UIApplicationWillResignActiveNotification object:UIApp];
        [center removeObserver:self.extension name:UIApplicationDidEnterBackgroundNotification object:UIApp];
        [center removeObserver:self.extension name:UIApplicationWillEnterForegroundNotification object:UIApp];
    } else {
        self.sceneID = [NSString stringWithFormat:@"sceneID:%@-%@", @"LiveProcess", self.dataUUID];
        FBSMutableSceneDefinition *definition = [PrivClass(FBSMutableSceneDefinition) definition];
        definition.identity = [PrivClass(FBSSceneIdentity) identityForIdentifier:self.sceneID];
        definition.clientIdentity = [PrivClass(FBSSceneClientIdentity) identityForProcessIdentity:processHandle.identity];
        definition.specification = specification;
        
        FBSMutableSceneParameters *parameters = [PrivClass(FBSMutableSceneParameters) parametersForSpecification:specification];
        [parameters updateSettingsWithBlock:updateSceneSettings];
        [parameters updateClientSettingsWithBlock:updateSceneClientSettings];
        FBScene *scene = [[PrivClass(FBSceneManager) sharedInstance] createSceneWithDefinition:definition initialParameters:parameters];
        self.presenter = [scene.uiPresentationManager createPresenterWithIdentifier:self.sceneID];
        [self.presenter modifyPresentationContext:^(UIMutableScenePresentationContext *context) {
            context.appearanceStyle = 2;
        }];
        [self.presenter activate];
        
        self.contentView = [[UIView alloc] init];
        [self.contentView addSubview:self.presenter.presentationView];
    }
    [self.view addSubview:_contentView];
    
    // If we have a staging URL scheme, pass it now
    NSString *launchUrl = [NSUserDefaults.standardUserDefaults stringForKey:@"launchAppUrlScheme"];
    if(launchUrl) {
        [NSUserDefaults.standardUserDefaults removeObjectForKey:@"launchAppUrlScheme"];
        [self openURLScheme:launchUrl];
    }
    
    __weak typeof(self) weakSelf = self;
    [self.extension setRequestInterruptionBlock:^(NSUUID *uuid) {
        [weakSelf appTerminationCleanUp];
    }];
    self.contentView.layer.anchorPoint = CGPointMake(0, 0);
    self.contentView.layer.position = CGPointMake(0, 0);
    
    [self.view.window.windowScene _registerSettingsDiffActionArray:@[self] forKey:self.sceneID];
    if (self.dataUUID.length) {
        [[AppSceneViewController bloomBoxActiveGuestScenes] setObject:self forKey:self.dataUUID];
        NSString *pending = [AppSceneViewController bloomBoxPendingStartupTitles][self.dataUUID];
        if (pending) [self bloomBoxShowStartupCover:pending];
        if (self.nikaidoSession.length && self.nikaidoProfileKey.length) {
            [BloomBoxNikaidoRuntime startGuestWithSession:self.nikaidoSession container:self.dataUUID profileKey:self.nikaidoProfileKey];
        }
    }
}

- (void)bloomBoxFocusNikaidoProfile {
    if (self.nikaidoSession.length && !self.isAppTerminationCleanUpCalled) {
        [BloomBoxNikaidoRuntime focusGuestWithSession:self.nikaidoSession];
    }
}

+ (NSString *)bloomBoxNikaidoGuestLog {
    NSURL *root = [LCSharedUtils appGroupPath];
    if (!root) return @"Nikaido: no se pudo acceder al contenedor compartido.";
    NSURL *file = [root URLByAppendingPathComponent:@"Library/BloomBoxDiagnostics/nikaido-guest.log"];
    NSString *content = [NSString stringWithContentsOfURL:file
                                    encoding:NSUTF8StringEncoding error:nil];
    if (!content.length) return @"Nikaido: sin eventos de LiveProcess. Abre primero un juego y vuelve a intentar.";
    if (content.length > 12000) content = [content substringFromIndex:content.length - 12000];
    return [@"Nikaido LiveProcess - registros sin nombres de apps\n" stringByAppendingString:content];
}

- (void)terminate {
    if(self.isAppRunning) {
        [self.extension _kill:SIGTERM];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self.extension _kill:SIGKILL];
        });
    }
}

- (void)_performActionsForUIScene:(UIScene *)scene withUpdatedFBSScene:(id)fbsScene settingsDiff:(FBSSceneSettingsDiff *)diff fromSettings:(UIApplicationSceneSettings *)settings transitionContext:(id)context lifecycleActionType:(uint32_t)actionType {
    if(!self.isAppRunning) {
        [self appTerminationCleanUp];
    }
    if(!diff) return;
    
    UIMutableApplicationSceneSettings *baseSettings = [diff settingsByApplyingToMutableCopyOfSettings:settings];
    UIApplicationSceneTransitionContext *newContext = [context copy];
    newContext.actions = nil;
    [self.delegate appSceneVC:self didUpdateFromSettings:baseSettings transitionContext:newContext lifecycleActionType:actionType];
    if (self.isNativeWindow && actionType == 2) [self bloomBoxFocusNikaidoProfile];
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    // The iOS 27 hosted scene must learn about real window-size changes even
    // when UIKit is autoresizing its child view. Without this, a JIT guest
    // retains the portrait framebuffer after a landscape rotation.
    if (self.contentView && self.presenter &&
        !CGSizeEqualToSize(self.lastReportedGuestViewSize, self.view.bounds.size)) {
        self.lastReportedGuestViewSize = self.view.bounds.size;
        [self updateFrameWithSettingsBlock:nil];
    }
}
- (void)updateFrameWithSettingsBlock:(void (^)(UIMutableApplicationSceneSettings *settings))block {
    __block int currentDebounceToken = ++_resizeDebounceToken;
    dispatch_block_t queueBlock = ^{
        if(currentDebounceToken != self.resizeDebounceToken) {
            return;
        }
        [self updateSettingsWithBlock:^(UIMutableApplicationSceneSettings *settings) {
            settings.deviceOrientation = UIDevice.currentDevice.orientation;
            settings.interfaceOrientation = self.view.window.windowScene.interfaceOrientation;
            CGRect frame = self.view.frame;
            if(!self.usesHostingControllerAPI) {
                frame.size.width /= self.scaleRatio;
                frame.size.height /= self.scaleRatio;
            }
            // Normalize only when the frame is actually in the wrong
            // orientation. Swapping an already-landscape frame turned 786x1704
            // into a portrait framebuffer on a landscape iPhone.
            BOOL landscape = UIInterfaceOrientationIsLandscape(settings.interfaceOrientation);
            if ((landscape && frame.size.width < frame.size.height) ||
                (!landscape && frame.size.width > frame.size.height)) {
                CGSize size = frame.size;
                frame.size.width = size.height;
                frame.size.height = size.width;
            }
            settings.frame = frame;
            if(block) {
                block(settings);
            }
        }];
    };
    if(_shouldSkipDebounceOnce) {
        _shouldSkipDebounceOnce = NO;
        queueBlock();
    } else {
        dispatch_time_t delay = dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC));
        dispatch_after(delay, dispatch_get_main_queue(), queueBlock);
    }
}
- (void)updateSettingsWithBlock:(void(^)(UIMutableApplicationSceneSettings *settings))updateSettingsBlock {
    if(_shouldIgnoreSceneUpdates) {
        // Ignore all updates when in PiP mode
        return;
    }
    
    if(!_hostingController && self.contentView) {
        // Legacy path
        [self.presenter.scene updateSettingsWithBlock:updateSettingsBlock];
        return;
    }
    
    /// iOS 18.0 path, most are automatically handled by setting values to _UISceneHostingViewController
    /// This is also reachable on legacy path when contentView is nil during early setup
    UIMutableApplicationSceneSettings *tempSettings = [self.presenter.scene.settings mutableCopy];
    if(!tempSettings) {
        tempSettings = [UIMutableApplicationSceneSettings new];
    }
    updateSettingsBlock(tempSettings);
    CGRect frame = tempSettings.frame;
    // The iOS 18+ hosting view is in scene coordinates already. Only
    // transpose if the proposed frame disagrees with the interface orientation.
    BOOL landscape = UIInterfaceOrientationIsLandscape(tempSettings.interfaceOrientation);
    if ((landscape && frame.size.width < frame.size.height) ||
        (!landscape && frame.size.width > frame.size.height)) {
        frame = CGRectMake(frame.origin.x, frame.origin.y, frame.size.height, frame.size.width);
    }
    
    if (self.contentView) {
        BOOL isiOS26 = NO;
        if(@available(iOS 19.0, *)) { if(@available(iOS 27.0, *)) {} else isiOS26 = YES; }
        // Discard position
        frame.origin = CGPointZero;
        self.contentView.frame = frame;
    } else {
        // This method can be called while contentView is nil to set up initial frame
        self.view.frame = frame;
    }
}

- (BOOL)isAppRunning {
    return _pid > 0 && getpgid(_pid) > 0;
}

- (void)appTerminationCleanUp {
    if(_isAppTerminationCleanUpCalled) {
        return;
    }
    _isAppTerminationCleanUpCalled = true;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.dataUUID.length &&
            [[AppSceneViewController bloomBoxActiveGuestScenes] objectForKey:self.dataUUID] == self) {
            [[AppSceneViewController bloomBoxActiveGuestScenes] removeObjectForKey:self.dataUUID];
            [[AppSceneViewController bloomBoxPendingStartupTitles] removeObjectForKey:self.dataUUID];
        }
        [self bloomBoxHideStartupCover];
        if(self.sceneID) {
            [[PrivClass(FBSceneManager) sharedInstance] destroyScene:self.sceneID withTransitionContext:nil];
        }
        if(self.usesHostingControllerAPI) {
            if(@available(iOS 17.0, *)) {
                [self.hostingController invalidate];
                [self.hostingController.sceneViewController removeFromParentViewController];
                self.hostingController = nil;
            }
        } else if(self.presenter){
            [self.presenter deactivate];
            [self.presenter invalidate];
        }
        self.presenter = nil;
        
        if (self.nikaidoSession.length) [BloomBoxNikaidoRuntime endGuestWithSession:self.nikaidoSession];
        [self.delegate appSceneVCAppDidExit:self];
        // Release BloomBox's per-app orientation lock only after the guest
        // process has actually exited, not when the JIT modal is dismissed.
        [[NSNotificationCenter defaultCenter] postNotificationName:@"BloomBoxGuestSceneDidExit"
                                                            object:self.bundleId];
        [MultitaskManager unregisterMultitaskContainerWithContainer:self.dataUUID];
    });
}

- (void)setBackgroundNotificationEnabled:(bool)enabled {
    if(self.usesHostingControllerAPI) {
        /// Issue with new API: FBSSceneObserver takes priority over to send UIApplicationWillResignActiveNotification regressed #942,
        /// so here we make it foreground (UIApplicationDidBecomeActiveNotification) again.
        [self.presenter.scene updateSettingsWithBlock:^(UIMutableApplicationSceneSettings *settings) {
            settings.foreground = YES;
            settings.deactivationReasons = 0;
        }];
        return;
    }
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    if(enabled) {
        // Re-add UIApplicationDidEnterBackgroundNotification
        [center addObserver:self.extension selector:@selector(_hostDidEnterBackgroundNote:) name:UIApplicationDidEnterBackgroundNotification object:UIApp];
        [center addObserver:self.extension selector:@selector(_hostWillResignActiveNote:) name:UIApplicationWillResignActiveNotification object:UIApp];
    } else {
        // Remove UIApplicationDidEnterBackgroundNotification so apps like YouTube can continue playing video
        [center removeObserver:self.extension name:UIApplicationDidEnterBackgroundNotification object:UIApp];
        [center removeObserver:self.extension name:UIApplicationWillResignActiveNotification object:UIApp];
    }
}

- (void)viewDidMoveToWindow:(UIWindow *)newWindow shouldAppearOrDisappear:(BOOL)appear {
    [super viewDidMoveToWindow:newWindow shouldAppearOrDisappear:appear];
    if(!newWindow) {
        if(self.sceneID) {
            [self.view.window.windowScene _unregisterSettingsDiffActionArrayForKey:self.sceneID];
        }
        self.delegate = nil;
    }
}

- (void)openURLScheme:(NSString *)urlString {
    [self.presenter.scene updateSettingsWithTransitionBlock:^(id settings) {
        // pull from UserDefaults.standard.setValue(launchURLStr, forKey: "launchAppUrlScheme")
        UIApplicationSceneTransitionContext *context = [UIApplicationSceneTransitionContext new];
        NSURL *url = [NSURL URLWithString:urlString];
        context.payload = @{UIApplicationLaunchOptionsURLKey: urlString};
        context.actions = [NSSet setWithObject:[[UIOpenURLAction alloc] initWithURL:url]];
        return context;
    }];
}

- (void)handleStatusBarTapAction:(UIAction *)action {
    [self.presenter.scene updateSettingsWithTransitionBlock:^(id settings) {
        UIApplicationSceneTransitionContext *context = [UIApplicationSceneTransitionContext new];
        context.actions = [NSSet setWithObject:action];
        return context;
    }];
}

- (BOOL)usesHostingControllerAPI {
    return _hostingController != nil;
}

@end
 
