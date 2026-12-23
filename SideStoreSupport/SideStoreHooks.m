//
//  SideStoreHooks.m
//  LiveContainer
//
//  Created by s s on 2026/8/6.
//
#include "../LiveContainer/utils.h"
#include "../LiveContainer/LCSharedUtils.h"
#include "XPCServer.h"
#import <sys/sysctl.h>
@import UserNotifications;
@import UIKit;

@interface LCAuthorizedNotificationSettings : UNNotificationSettings
@end

@implementation LCAuthorizedNotificationSettings

- (UNAuthorizationStatus)authorizationStatus {
    return UNAuthorizationStatusAuthorized;
}

@end

static NSMutableDictionary<NSString *, UIWindow *> *SSVersionWindows;
static id SSSceneObserver;

@interface PassthroughWindow : UIWindow
@end

@implementation PassthroughWindow

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event
{
    return nil;
}

@end

@implementation UNUserNotificationCenter(SideStoreHooks)

- (void)lc_addNotificationRequest:(UNNotificationRequest*)request
            withCompletionHandler:(void (^)(NSError* error))completionHandler {
    LiveProcessSideStoreHandler* handler = [PrivClass(LiveProcessSideStoreHandler) shared];
    [handler.server addNotificationRequest:request];
    if (completionHandler) {
        completionHandler(nil);
    }
}

- (void)lc_removePendingNotificationRequestsWithIdentifiers:(NSArray<NSString*>*)identifiers {
    LiveProcessSideStoreHandler* handler = [PrivClass(LiveProcessSideStoreHandler) shared];
    [handler.server removePendingNotificationRequestsWithIdentifiers:identifiers];
}

- (void)lc_getNotificationSettingsWithCompletionHandler:(void (^)(UNNotificationSettings* settings))completionHandler {
    if (!completionHandler) {
        return;
    }

    UNNotificationSettings* settings = class_createInstance(LCAuthorizedNotificationSettings.class, 0);
    completionHandler(settings);
}

@end

@implementation NSBundle(SideStoreHooks)

+ (NSString*)hook_appbundleIdentifier {
    return @"com.kdt.livecontainer";
}

+ (NSString*)hook_storeAppBundleIdentifier {
    return @"com.kdt.livecontainer";
}

- (NSString*)hook_altstoreAppGroup {
    return LCSharedUtils.appGroupID;
}

+ (NSString*)hook_baseAltStoreAppGroupID {
    return @"group.com.SideStore.SideStore";
}

+ (NSBundle*)hook_activeBundle {
    if (!NSUserDefaults.isLiveProcess) return NSUserDefaults.lcMainBundle;
    
    static NSBundle* lcAppBundle = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        lcAppBundle = [NSBundle bundleWithURL: NSUserDefaults.lcMainBundle.bundleURL.URLByDeletingLastPathComponent.URLByDeletingLastPathComponent];
    });
    return lcAppBundle;
}

@end

NSURL* SideStoreSource_hook_altStoreSourceURL(id self, SEL cmd) {
    static NSURL* sourceURL = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sourceURL = [NSURL URLWithString:@"https://github.com/LiveContainer/LiveContainer/releases/download/1.0/apps_ss_lc.json"];
    });
    return sourceURL;
}
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wundeclared-selector"
void (*SideStoreMyAppsViewController_orig_viewDidload)(UICollectionViewController* self, SEL cmd) = nil;
void SideStoreMyAppsViewController_hook_viewDidload(UICollectionViewController* self, SEL cmd) {
    if(!SideStoreMyAppsViewController_orig_viewDidload) return;
    SideStoreMyAppsViewController_orig_viewDidload(self, cmd);
    
    UIImage *escapeImage = [UIImage systemImageNamed:@"escape"];
    UIBarButtonItem *escapeItem = [[UIBarButtonItem alloc] initWithImage:escapeImage
                                                                   style:UIBarButtonItemStylePlain
                                                                  target:self
                                                                  action:@selector(escapeButtonTapped:)];
        
    NSMutableArray* oldToolBarItems = [self.navigationItem.leftBarButtonItems mutableCopy];
    [oldToolBarItems addObject:escapeItem];
    self.navigationItem.leftBarButtonItems = oldToolBarItems;
}

void SideStoreMyAppsViewController_hook_escapeButtonTapped(UICollectionViewController* self, SEL cmd, id target) {
    [LCSharedUtils launchToGuestAppWithClassicMode:0];
}





static void SSInstallVersionWindow(UIWindowScene *windowScene)
{
    NSString *identifier = windowScene.session.persistentIdentifier;
    if (identifier.length == 0 || SSVersionWindows[identifier] != nil) {
        return;
    }
    
    
    NSString* LCVersion = [NSString stringWithFormat:@"%@-%@",
                         NSUserDefaults.lcMainBundle.infoDictionary[@"CFBundleShortVersionString"],
                         NSUserDefaults.lcMainBundle.infoDictionary[@"LCVersionInfo"]];
    
    NSString* SSVersion = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    
    NSString *osVersion = [[UIDevice currentDevice] systemVersion];
    size_t size = 32;
    char iosBuild[32];
    sysctlbyname("kern.osversion", iosBuild, &size, NULL, 0);
    bool isPhone = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone;
    NSString* allVersionString = [NSString stringWithFormat:isPhone ? @"LC %@, SS %@\niOS %@ (%s)" : @"LC %@, SS %@, iOS %@ (%s)", LCVersion, SSVersion, osVersion, iosBuild];

    UILabel* versionLabel = [UILabel new];
    versionLabel.translatesAutoresizingMaskIntoConstraints = NO;
    versionLabel.font = [UIFont systemFontOfSize:9 weight:UIFontWeightRegular];
    versionLabel.textColor = UIColor.labelColor;
    versionLabel.textAlignment = NSTextAlignmentCenter;
    versionLabel.userInteractionEnabled = NO;
    versionLabel.text = allVersionString;
    versionLabel.numberOfLines = 0;
    versionLabel.lineBreakMode = NSLineBreakByWordWrapping;
    
    UIViewController *rootController = [[UIViewController alloc] init];
    rootController.view.backgroundColor = UIColor.clearColor;
    [rootController.view addSubview:versionLabel];
    
    if(windowScene.keyWindow.safeAreaInsets.bottom == 0) {
        // old devices with no bottom safe area
        [NSLayoutConstraint activateConstraints:@[
            [versionLabel.centerXAnchor constraintEqualToAnchor:rootController.view.centerXAnchor],
            [versionLabel.topAnchor constraintEqualToAnchor: rootController.view.safeAreaLayoutGuide.topAnchor]
        ]];
    } else {
        // new devices
        [NSLayoutConstraint activateConstraints:@[
            [versionLabel.centerXAnchor constraintEqualToAnchor:rootController.view.centerXAnchor],
            [versionLabel.bottomAnchor constraintEqualToAnchor: rootController.view.safeAreaLayoutGuide.bottomAnchor
                                                      constant: isPhone ? 22 : 0]
        ]];
    }
    PassthroughWindow *window = [[PassthroughWindow alloc] initWithWindowScene:windowScene];

    window.rootViewController = rootController;
    window.backgroundColor = UIColor.clearColor;

    window.windowLevel = UIWindowLevelAlert;

    window.hidden = NO;

    SSVersionWindows[identifier] = window;
}


// Install the RAM+ observer into newly-created sessions and the shared session.
// The protocol itself only accepts Apple's App ID list endpoint with an active request.
@implementation NSURLSessionConfiguration(BloomBoxRAM)
- (NSArray<Class> *)bb_ramProtocolClasses {
    NSArray<Class> *original = [self bb_ramProtocolClasses] ?: @[];
    Class protocol = NSClassFromString(@"BloomBoxRAMProtocol");
    if (!protocol || [original containsObject:protocol]) return original;
    return [@[protocol] arrayByAddingObjectsFromArray:original];
}
@end

// BloomBox login repair for the pinned SideStore 0.7.0 framework.
// The original authentication flow remains entirely in SideStore. This panel
// only performs the same public metadata request as Remote Server Sync.
// No access to account text fields, Apple login requests, Keychain or ADI.
#import <objc/runtime.h>
#import <objc/message.h>

static NSString *BBAnisetteText(NSString *es, NSString *en, NSString *pt) {
    NSString *language = NSLocale.preferredLanguages.firstObject;
    return [language hasPrefix:@"es"] ? es : [language hasPrefix:@"pt"] ? pt : en;
}

static UIButton *BBFindSignInButton(UIView *view, UIViewController *controller) {
    if ([view isKindOfClass:UIButton.class]) {
        UIButton *button = (UIButton *)view;
        if ([[button actionsForTarget:controller forControlEvent:UIControlEventPrimaryActionTriggered] containsObject:@"authenticate"])
            return button;
    }
    for (UIView *child in view.subviews) {
        UIButton *button = BBFindSignInButton(child, controller);
        if (button) return button;
    }
    return nil;
}

@interface BBAnisetteLoginPanel : NSObject
@property(nonatomic, weak) UIViewController *controller;
@property(nonatomic, weak) UIButton *signInButton;
@property(nonatomic, strong) UIButton *repairButton;
@property(nonatomic, strong) UILabel *statusLabel;
@property(nonatomic, strong) UIActivityIndicatorView *spinner;
@property(nonatomic, assign) BOOL busy;
- (void)startManualRepair;
- (void)startSync;
@end

@implementation BBAnisetteLoginPanel
- (BOOL)authenticationBusy {
    SEL selector = NSSelectorFromString(@"isIndicatingActivity");
    if (![self.signInButton respondsToSelector:selector]) return !self.signInButton.userInteractionEnabled;
    BOOL (*readActivity)(id, SEL) = (BOOL (*)(id, SEL))objc_msgSend;
    return readActivity(self.signInButton, selector);
}

- (void)finish:(BOOL)success message:(NSString *)message {
    self.busy = NO;
    [self.spinner stopAnimating];
    self.repairButton.enabled = YES;
    self.statusLabel.textColor = success ? [UIColor colorWithRed:0.65 green:1 blue:0.72 alpha:1] : [UIColor colorWithWhite:1 alpha:0.85];
    self.statusLabel.text = message;
}

- (void)startManualRepair {
    if (self.busy) return;
    if ([self authenticationBusy]) {
        self.statusLabel.text = BBAnisetteText(@"Termina el inicio de sesión antes de reparar.", @"Finish signing in before repairing.", @"Conclua o início de sessão antes de reparar.");
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:BBAnisetteText(@"Reparar conexión", @"Repair connection", @"Reparar conexão")
        message:BBAnisetteText(@"Sincronizar solo la configuración pública del servidor seleccionado.",
                               @"Sync only the selected server’s public configuration.",
                               @"Sincronizar apenas a configuração pública do servidor selecionado.")
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:BBAnisetteText(@"Cancelar", @"Cancel", @"Cancelar") style:UIAlertActionStyleCancel handler:nil]];
    __weak BBAnisetteLoginPanel *weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:BBAnisetteText(@"Sincronizar", @"Sync", @"Sincronizar") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [weakSelf startSync];
    }]];
    [self.controller presentViewController:alert animated:YES completion:nil];
}

- (void)startSync {
    if (self.busy || [self authenticationBusy]) return;
    NSString *unchanged = BBAnisetteText(@"Sin cambios confirmados. Revisa el servidor y la conexión.",
                                        @"No confirmed change. Check the server and connection.",
                                        @"Nenhuma alteração confirmada. Verifique o servidor e a conexão.");
    Class engine = NSClassFromString(@"BBLoginManualSync");
    SEL sync = NSSelectorFromString(@"runWithCheck:completion:");
    if (![engine respondsToSelector:sync]) { [self finish:NO message:unchanged]; return; }
    self.busy = YES;
    self.repairButton.enabled = NO;
    self.statusLabel.text = BBAnisetteText(@"Sincronizando Anisette…", @"Syncing Anisette…", @"Sincronizando Anisette…");
    [self.spinner startAnimating];
    __weak BBAnisetteLoginPanel *weakSelf = self;
    void (*run)(id, SEL, BOOL (^)(void), void (^)(BOOL)) =
        (void (*)(id, SEL, BOOL (^)(void), void (^)(BOOL)))objc_msgSend;
    run(engine, sync, ^BOOL{
        BBAnisetteLoginPanel *panel = weakSelf;
        return panel.controller.viewIfLoaded.window != nil && ![panel authenticationBusy];
    }, ^(BOOL changed) {
        [weakSelf finish:changed message:changed ?
            BBAnisetteText(@"Configuración actualizada.", @"Configuration updated.", @"Configuração atualizada.") : unchanged];
    });
}
@end

static char BBAnisettePanelKey;
static void (*BBAuthOriginalViewDidLoad)(UIViewController *, SEL);
static void (*BBAuthOriginalAuthenticate)(UIViewController *, SEL);

static void BBAuthViewDidLoad(UIViewController *controller, SEL cmd) {
    BBAuthOriginalViewDidLoad(controller, cmd);
    if (objc_getAssociatedObject(controller, &BBAnisettePanelKey)) return;
    UIButton *signIn = BBFindSignInButton(controller.view, controller);
    if (!signIn) {
        // The pinned storyboard exposes only this button as the outlet.
        @try {
            id outlet = [controller valueForKey:@"signInButton"];
            if ([outlet isKindOfClass:UIButton.class]) signIn = outlet;
        } @catch (NSException *exception) {}
    }
    if (![signIn.superview isKindOfClass:UIStackView.class]) return;
    UIStackView *parent = (UIStackView *)signIn.superview;
    NSUInteger index = [parent.arrangedSubviews indexOfObjectIdenticalTo:signIn];
    if (index == NSNotFound) return;
    BBAnisetteLoginPanel *panel = [BBAnisetteLoginPanel new];
    panel.controller = controller;
    panel.signInButton = signIn;
    panel.repairButton = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *config = [UIButtonConfiguration plainButtonConfiguration];
    config.title = BBAnisetteText(@"Reparar conexión", @"Repair connection", @"Reparar conexão");
    config.image = [UIImage systemImageNamed:@"arrow.clockwise"];
    config.imagePadding = 7;
    config.baseForegroundColor = UIColor.whiteColor;
    panel.repairButton.configuration = config;
    panel.repairButton.accessibilityIdentifier = @"bloombox.sidestore.repairConnection";
    [panel.repairButton addTarget:panel action:@selector(startManualRepair) forControlEvents:UIControlEventTouchUpInside];
    [panel.repairButton.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    panel.statusLabel = [UILabel new];
    panel.statusLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    panel.statusLabel.adjustsFontForContentSizeCategory = YES;
    panel.statusLabel.textColor = [UIColor colorWithWhite:1 alpha:0.75];
    panel.statusLabel.numberOfLines = 0;
    panel.statusLabel.textAlignment = NSTextAlignmentCenter;
    panel.statusLabel.accessibilityIdentifier = @"bloombox.sidestore.anisetteStatus";
    panel.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    panel.spinner.color = UIColor.whiteColor;
    panel.spinner.hidesWhenStopped = YES;
    UIStackView *status = [[UIStackView alloc] initWithArrangedSubviews:@[panel.spinner, panel.statusLabel]];
    status.axis = UILayoutConstraintAxisHorizontal;
    status.alignment = UIStackViewAlignmentCenter;
    status.spacing = 6;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[panel.repairButton, status]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 2;
    [parent insertArrangedSubview:stack atIndex:index + 1];
    [parent setCustomSpacing:8 afterView:signIn];
    objc_setAssociatedObject(controller, &BBAnisettePanelKey, panel, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    panel.statusLabel.text = BBAnisetteText(@"Ayuda de conexión de SideStore", @"SideStore connection help", @"Ajuda de conexão do SideStore");
}

static void BBAuthAuthenticate(UIViewController *controller, SEL cmd) {
    BBAnisetteLoginPanel *panel = objc_getAssociatedObject(controller, &BBAnisettePanelKey);
    if (panel.busy) return;
    BBAuthOriginalAuthenticate(controller, cmd);
}

static IMP BBInstallAuthMethod(Class cls, SEL sel, IMP replacement) {
    Method method = class_getInstanceMethod(cls, sel);
    if (!method) return NULL;
    IMP original = method_getImplementation(method);
    // Never replace an inherited UIViewController implementation globally.
    if (!class_addMethod(cls, sel, replacement, method_getTypeEncoding(method)))
        method_setImplementation(method, replacement);
    return original;
}

static void BBInstallAnisetteLoginHook(void) {
    Class cls = NSClassFromString(@"SideStore.AuthenticationViewController") ?:
                NSClassFromString(@"AltStore.AuthenticationViewController") ?:
                NSClassFromString(@"AuthenticationViewController");
    if (!cls || ![cls isSubclassOfClass:UIViewController.class] || BBAuthOriginalViewDidLoad) return;
    SEL auth = NSSelectorFromString(@"authenticate");
    if (!class_getInstanceMethod(cls, auth)) return;
    BBAuthOriginalAuthenticate = (void (*)(UIViewController *, SEL))BBInstallAuthMethod(cls, auth, (IMP)BBAuthAuthenticate);
    BBAuthOriginalViewDidLoad = (void (*)(UIViewController *, SEL))BBInstallAuthMethod(cls, @selector(viewDidLoad), (IMP)BBAuthViewDidLoad);
}

// Account entry from BloomBox: a short-lived request contains only an ID,
// mode and expiry. Route to SideStore's own authentication controller.
@interface BBAccountReturnTarget : NSObject
- (void)returnToBloomBox;
@end
@implementation BBAccountReturnTarget
- (void)returnToBloomBox { [LCSharedUtils launchToGuestAppWithClassicMode:0]; }
@end

static char BBAccountReturnKey;
static void (*BBAccountOriginalTabAppear)(UITabBarController *, SEL, BOOL);

static Class BBAccountControllerClass(NSString *name) {
    return NSClassFromString([@"SideStore." stringByAppendingString:name]) ?:
           NSClassFromString([@"AltStore." stringByAppendingString:name]) ?:
           NSClassFromString(name);
}

static void BBAccountShowNativeLogin(UITableViewController *settings, NSUInteger remaining) {
    if (!settings.viewIfLoaded.window || settings.presentedViewController ||
        settings.navigationController.presentedViewController) {
        if (remaining > 0) {
            __weak UITableViewController *weakSettings = settings;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (weakSettings) BBAccountShowNativeLogin(weakSettings, remaining - 1);
            });
        }
        return;
    }
    UITableView *table = settings.tableView;
    // The pinned SettingsVC's signIn section is section zero.
    // Use its existing action only while the native sign-in row is present.
    if ([table numberOfSections] > 0 && [table numberOfRowsInSection:0] == 1 &&
        [settings respondsToSelector:@selector(tableView:didSelectRowAtIndexPath:)]) {
        [settings tableView:table didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    }
}

// Routes scroll to existing controls only; never invoke destructive operations.
static void BBSettingsScroll(UITableViewController *settings, NSString *mode, NSUInteger remaining) {
    if (!settings.viewIfLoaded.window || settings.presentedViewController ||
        settings.navigationController.presentedViewController) {
        if (remaining > 0) {
            __weak UITableViewController *weakSettings = settings;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (weakSettings) BBSettingsScroll(weakSettings, mode, remaining - 1);
            });
        }
        return;
    }
    UITableView *table = settings.tableView;
    NSInteger section = 9, row = 0;
    if ([mode isEqualToString:@"renewal"]) { section = 4; }
    else if ([mode isEqualToString:@"diagnostics"]) { section = 6; }
    else {
        // Exact section and row layout of the pinned 044bd72a settings controller.
        NSDictionary<NSString *, NSNumber *> *rows = @{
            @"jit": @2, @"pairing": @3, @"anisette": @4, @"connection": @5,
            @"discovery": @6, @"devices": @7, @"profiles": @8,
            @"certificates": @9, @"backups": @10, @"customizations": @11
        };
        NSNumber *target = rows[mode];
        if (!target) return;
        row = target.integerValue;
        if (table.numberOfSections <= section) return;
        NSInteger count = [table numberOfRowsInSection:section];
        if (count != 11 && count != 12) return;
        if (count == 11) {
            if (row == 4) { row = 0; } // local Anisette: show section, not another action
            else if (row > 4) row--;
        }
    }
    if (table.numberOfSections > section && [table numberOfRowsInSection:section] > row) {
        [table scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:section]
                     atScrollPosition:UITableViewScrollPositionTop animated:NO];
    }
}

static void BBAccountTabAppear(UITabBarController *tab, SEL cmd, BOOL animated) {
    BBAccountOriginalTabAppear(tab, cmd, animated);
    NSString *group = LCSharedUtils.appGroupID;
    NSUserDefaults *defaults = group.length ? [[NSUserDefaults alloc] initWithSuiteName:group] : nil;
    NSDictionary *request = [defaults dictionaryForKey:@"BloomBoxNativeAccountRequestV1"];
    if (!request) return;
    [defaults removeObjectForKey:@"BloomBoxNativeAccountRequestV1"];
    [defaults synchronize];
    NSString *nonce = request[@"id"], *mode = request[@"mode"];
    NSDate *expiry = request[@"expires"];
    if (![nonce isKindOfClass:NSString.class] || ![[NSUUID alloc] initWithUUIDString:nonce] ||
        ![expiry isKindOfClass:NSDate.class] || [expiry timeIntervalSinceNow] <= 0 ||
        [expiry timeIntervalSinceNow] > 125 ||
        ![mode isKindOfClass:NSString.class] || ![@[@"signin", @"manage", @"apps", @"sources", @"renewal", @"certificates",
            @"profiles", @"devices", @"pairing", @"anisette", @"connection", @"discovery",
            @"jit", @"backups", @"customizations", @"diagnostics"] containsObject:mode]) return;
    BOOL isApps = [mode isEqualToString:@"apps"];
    BOOL isSources = [mode isEqualToString:@"sources"];
    Class cls = BBAccountControllerClass(isApps ? @"MyAppsViewController" : (isSources ? @"SourcesViewController" : @"SettingsViewController"));
    if (!cls || ![cls isSubclassOfClass:UIViewController.class]) return;
    if (!isApps && !isSources && ![cls isSubclassOfClass:UITableViewController.class]) return;
    for (UIViewController *candidate in tab.viewControllers) {
        UIViewController *root = [candidate isKindOfClass:UINavigationController.class] ?
            ((UINavigationController *)candidate).viewControllers.firstObject : candidate;
        if (![root isKindOfClass:cls]) continue;
        UIViewController *settings = root;
        if (!objc_getAssociatedObject(settings, &BBAccountReturnKey)) {
            BBAccountReturnTarget *target = [BBAccountReturnTarget new];
            UIBarButtonItem *back = [[UIBarButtonItem alloc] initWithTitle:@"BloomBox" style:UIBarButtonItemStylePlain
                target:target action:@selector(returnToBloomBox)];
            NSMutableArray *items = [settings.navigationItem.leftBarButtonItems mutableCopy] ?: [NSMutableArray array];
            [items insertObject:back atIndex:0];
            settings.navigationItem.leftBarButtonItems = items;
            objc_setAssociatedObject(settings, &BBAccountReturnKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        tab.selectedViewController = candidate;
        if ([mode isEqualToString:@"signin"]) {
            __weak UITableViewController *weakSettings = (UITableViewController *)settings;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (weakSettings) BBAccountShowNativeLogin(weakSettings, 8);
            });
        } else if (!isApps && !isSources && ![mode isEqualToString:@"manage"]) {
            __weak UITableViewController *weakSettings = (UITableViewController *)settings;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (weakSettings) BBSettingsScroll(weakSettings, mode, 8);
            });
        }
        break;
    }
}

static void BBInstallAccountEntryHook(void) {
    Class cls = BBAccountControllerClass(@"TabBarController");
    if (!cls || ![cls isSubclassOfClass:UITabBarController.class] || BBAccountOriginalTabAppear) return;
    BBAccountOriginalTabAppear = (void (*)(UITabBarController *, SEL, BOOL))
        BBInstallAuthMethod(cls, @selector(viewDidAppear:), (IMP)BBAccountTabAppear);
}

// BloomSign Beta 2: bounded, typed preference commands are applied only
// inside the embedded signer, after its guest defaults have been installed.
// A receipt is separate from the command, so a newer host edit is never removed.
static NSDictionary *BBReadPreferenceCommand(NSURL *url) {
    NSNumber *regular = nil, *symlink = nil, *size = nil;
    if (![url getResourceValue:&regular forKey:NSURLIsRegularFileKey error:nil] || !regular.boolValue ||
        ![url getResourceValue:&symlink forKey:NSURLIsSymbolicLinkKey error:nil] || symlink.boolValue ||
        ![url getResourceValue:&size forKey:NSURLFileSizeKey error:nil] || size.unsignedLongLongValue == 0 ||
        size.unsignedLongLongValue > 4096) return nil;
    NSData *data = [NSData dataWithContentsOfURL:url];
    if (!data || data.length > 4096) return nil;
    id object = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:nil error:nil];
    if (![object isKindOfClass:NSDictionary.class]) return nil;
    NSDictionary *command = object;
    id nonce = command[@"id"], value = command[@"value"];
    if (command.count != 2 || ![nonce isKindOfClass:NSString.class] ||
        ![[NSUUID alloc] initWithUUIDString:nonce] || ![value isKindOfClass:NSNumber.class] ||
        CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID()) return nil;
    return command;
}

static void BBApplyNativePreferences(void) {
    NSURL *root = LCSharedUtils.appGroupPath;
    if (!root) return;
    NSArray<NSString *> *keys = @[@"isBackgroundRefreshEnabled", @"isCellularRefreshEnabled",
        @"isIdleTimeoutDisableEnabled", @"isAutoLaunchAppAfterInstallEnabled",
        @"useLocalVPN", @"useOnDeviceAnisette", @"disableAnisetteRotation", @"customizeAppId", @"customizeProvisioningProfile", @"customizeInfoPlist", @"customizeEntitlements", @"customizeAppIcon"];
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    for (NSString *key in keys) {
        NSURL *request = [root URLByAppendingPathComponent:[NSString stringWithFormat:@"BloomSign-pref-v1-%@.plist", key]];
        NSURL *receipt = [root URLByAppendingPathComponent:[NSString stringWithFormat:@"BloomSign-applied-v1-%@.plist", key]];
        NSDictionary *command = BBReadPreferenceCommand(request);
        if (!command || [command isEqualToDictionary:BBReadPreferenceCommand(receipt)]) continue;
        NSNumber *symlink = nil;
        [receipt getResourceValue:&symlink forKey:NSURLIsSymbolicLinkKey error:nil];
        if (symlink.boolValue) continue;
        [prefs setBool:[command[@"value"] boolValue] forKey:key];
        if (![prefs synchronize] || [prefs boolForKey:key] != [command[@"value"] boolValue]) continue;
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:command format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
        [data writeToURL:receipt options:NSDataWritingAtomic | NSDataWritingFileProtectionComplete error:nil];
    }
}

void installSideStoreHooks(void) {
    BBApplyNativePreferences();
    Class ramProtocol = NSClassFromString(@"BloomBoxRAMProtocol");
    if (ramProtocol) {
        [NSURLProtocol registerClass:ramProtocol];
        swizzle(NSURLSessionConfiguration.class, @selector(protocolClasses), @selector(bb_ramProtocolClasses));
    }


    swizzleClassMethod(NSBundle.class, @selector(appbundleIdentifier), @selector(hook_appbundleIdentifier));
    swizzleClassMethod(NSBundle.class, @selector(storeAppBundleIdentifier), @selector(hook_storeAppBundleIdentifier));
    swizzle(NSBundle.class, @selector(altstoreAppGroup), @selector(hook_altstoreAppGroup));
    swizzleClassMethod(NSBundle.class, @selector(activeBundle), @selector(hook_activeBundle));
    swizzleClassMethod(NSBundle.class, @selector(baseAltStoreAppGroupID), @selector(hook_baseAltStoreAppGroupID));
    
    // replace altStoreSourceURL
    Method altStoreSourceURLMethod = class_getClassMethod(PrivClass(Source), @selector(altStoreSourceURL));
    method_setImplementation(altStoreSourceURLMethod, (IMP)SideStoreSource_hook_altStoreSourceURL);
    
    if (!NSUserDefaults.isLiveProcess) {
        BBInstallAnisetteLoginHook();
        BBInstallAccountEntryHook();
        // add escape button
        Method viewDidLoadMethod = class_getInstanceMethod(PrivClass(MyAppsViewController), @selector(viewDidLoad));
        SideStoreMyAppsViewController_orig_viewDidload = (void (*)(UICollectionViewController *, SEL))method_getImplementation(viewDidLoadMethod);
        method_setImplementation(viewDidLoadMethod, (IMP)SideStoreMyAppsViewController_hook_viewDidload);
        class_addMethod(PrivClass(MyAppsViewController), @selector(escapeButtonTapped:), (IMP)SideStoreMyAppsViewController_hook_escapeButtonTapped, "v@:@");
        
        // add version number
        SSVersionWindows = [NSMutableDictionary dictionary];

        SSSceneObserver =
        [NSNotificationCenter.defaultCenter addObserverForName:UISceneDidActivateNotification
                                                        object:nil
                                                         queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(NSNotification *notification) {
            UIScene *scene = notification.object;
            
            if ([scene isKindOfClass:UIWindowScene.class]) {
                SSInstallVersionWindow((UIWindowScene *)scene);
            }
        }];
        
        
        
    }
    

}
#pragma clang diagnostic pop

void installSideStoreNotificationHooks(void) {
    swizzle(UNUserNotificationCenter.class,
            @selector(addNotificationRequest:withCompletionHandler:),
            @selector(lc_addNotificationRequest:withCompletionHandler:));
    swizzle(UNUserNotificationCenter.class,
            @selector(removePendingNotificationRequestsWithIdentifiers:),
            @selector(lc_removePendingNotificationRequestsWithIdentifiers:));
    swizzle(UNUserNotificationCenter.class,
            @selector(getNotificationSettingsWithCompletionHandler:),
            @selector(lc_getNotificationSettingsWithCompletionHandler:));
}
