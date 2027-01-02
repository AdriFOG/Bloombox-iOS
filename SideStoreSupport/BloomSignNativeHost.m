// BloomSign headless host transport. Reuses LiveProcess with a private listener.
// The user must explicitly request each operation; no silent UI fallback.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "../LiveContainer/FoundationPrivate.h"
#import "../LiveContainer/LCSharedUtils.h"
#import "XPCServer.h"
#import <fcntl.h>
#import <sys/file.h>
#import <unistd.h>
#import <math.h>

@interface BloomSignNativeHost : NSObject <RefreshServer>
@property(nonatomic, strong) NSXPCListener *listener;
@property(nonatomic, strong) NSXPCConnection *connection;
@property(nonatomic, strong) NSExtension *extension;
@property(nonatomic, copy) NSString *operation;
@property(nonatomic, copy) void (^progress)(double);
@property(nonatomic, copy) void (^completion)(NSString *);
@property(nonatomic) BOOL launched;
@property(nonatomic) BOOL sent;
@property(nonatomic) BOOL done;
@property(nonatomic) int lockFD;
@property(nonatomic, strong) UIAlertController *authAlert;
@property(nonatomic, copy) void (^authReply)(NSString *);
+ (void)run:(NSString *)operation progress:(void (^)(double))progress completion:(void (^)(NSString *))completion;
@end

@implementation BloomSignNativeHost
static BloomSignNativeHost *active = nil;

+ (void)run:(NSString *)operation progress:(void (^)(double))progress completion:(void (^)(NSString *))completion {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (active) { completion(@"busy"); return; }
        BOOL permitted = [operation isEqualToString:@"refresh"] || [operation isEqualToString:@"refresh-status"] || [operation isEqualToString:@"configure"] ||
            [operation isEqualToString:@"account-check"] || [operation isEqualToString:@"account-signout"] ||
            [operation isEqualToString:@"account-login"];
        for (NSString *prefix in @[@"account-profile:", @"account-profile-check:", @"inventory:", @"sources:", @"source-add:", @"source-remove:", @"pairing:", @"install:", @"manage:", @"certificate-file:"]) {
            if ([operation hasPrefix:prefix] && [[NSUUID alloc] initWithUUIDString:[operation substringFromIndex:prefix.length]]) {
                permitted = YES;
                break;
            }
        }
        if (!permitted) {
            completion(@"unsupported"); return;
        }
        NSURL *root = [LCSharedUtils appGroupPath];
        if (!root) { completion(@"shared-container"); return; }
        NSURL *lockURL = [root URLByAppendingPathComponent:@"BloomSign-native-operation.lock"];
        int fd = open(lockURL.fileSystemRepresentation, O_CREAT | O_RDWR | O_NOFOLLOW, 0600);
        if (fd < 0) { completion(@"shared-container"); return; }
        if (flock(fd, LOCK_EX | LOCK_NB) != 0) { close(fd); completion(@"busy"); return; }
        BloomSignNativeHost *session = [BloomSignNativeHost new];
        session.lockFD = fd;
        session.operation = operation;
        session.progress = progress;
        session.completion = completion;
        active = session;
        [session start];
    });
}

- (void)start {
    NSURL *host = NSBundle.mainBundle.bundleURL;
    NSURL *signer = [host URLByAppendingPathComponent:@"Frameworks/SideStoreApp.framework"];
    NSDictionary *info = [NSBundle bundleWithURL:signer].infoDictionary;
    if (![info[@"BloomSignSourceAPIVersion"] isEqual:@1]) { [self end:@"source-api-unavailable"]; return; }
    NSURL *plugin = [NSBundle.mainBundle.builtInPlugInsURL URLByAppendingPathComponent:@"LiveProcess.appex"];
    NSString *identifier = [NSBundle bundleWithURL:plugin].bundleIdentifier;
    if (!identifier.length) { [self end:@"liveprocess-unavailable"]; return; }
    NSURL *home = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *data = [home URLByAppendingPathComponent:@"SideStore" isDirectory:YES];
    NSData *bookmark = bookmarkForURL(data);
    if (!bookmark) { [self end:@"signer-container-unavailable"]; return; }
    self.listener = startAnonymousListener(self);
    if (!self.listener) { [self end:@"listener-unavailable"]; return; }
    NSError *error = nil;
    self.extension = [NSExtension extensionWithIdentifier:identifier error:&error];
    if (!self.extension) { [self end:@"liveprocess-unavailable"]; return; }
    __weak typeof(self) weakSelf = self;
    [self.extension setRequestInterruptionBlock:^(NSUUID *uuid) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf end:@"interrupted"]; });
    }];
    [self.extension setRequestCancellationBlock:^(NSUUID *uuid, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf end:@"interrupted"]; });
    }];
    NSExtensionItem *item = [NSExtensionItem new];
    item.userInfo = @{@"selected": @"builtinSideStore", @"bookmarks": @[bookmark],
                      @"endpoint": self.listener.endpoint, @"lcHomePath": home.URLByDeletingLastPathComponent.path};
    [self.extension beginExtensionRequestWithInputItems:@[item] completion:^(NSUUID *uuid) {
        if (!uuid) dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf end:@"launch-failed"]; });
    }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        BloomSignNativeHost *strong = weakSelf;
        if (strong && !strong.sent) [strong end:@"launch-timeout"];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, ( ([self.operation hasPrefix:@"install:"] || [self.operation hasPrefix:@"manage:"] || [self.operation isEqualToString:@"account-login"]) ? 900 : 300 ) * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [weakSelf end:@"operation-timeout"];
    });
}

- (void)sendIfReady {
    if (self.done || self.sent || !self.launched || !self.connection) return;
    self.sent = YES;
    __weak typeof(self) weakSelf = self;
    id<RefreshClient> client = [self.connection remoteObjectProxyWithErrorHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf end:@"connection-failed"]; });
    }];
    [client refreshAllAppsWithIdentifier:@"BloomSignEngineV1" mangledTypeName:self.operation];
}
- (void)onConnection:(NSXPCConnection *)connection {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.done || self.connection) { [connection invalidate]; return; }
        connection.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(RefreshClient)];
        self.connection = connection;
        [self sendIfReady];
    });
}
- (void)finishedLaunching {
    dispatch_async(dispatch_get_main_queue(), ^{ self.launched = YES; [self sendIfReady]; });
}
- (void)updateProgress:(double)value {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.done && isfinite(value) && self.progress) self.progress(fmax(0, fmin(1, value)));
    });
}
- (void)finish:(NSString *)error {
    dispatch_async(dispatch_get_main_queue(), ^{ if (self.sent) [self end:error]; });
}
- (void)addNotificationRequest:(UNNotificationRequest *)request {
    [UNUserNotificationCenter.currentNotificationCenter addNotificationRequest:request withCompletionHandler:nil];
}
- (void)removePendingNotificationRequestsWithIdentifiers:(NSArray<NSString *> *)identifiers {
    [UNUserNotificationCenter.currentNotificationCenter removePendingNotificationRequestsWithIdentifiers:identifiers];
}
- (void)finishAuthPrompt:(NSArray<NSString *> *)values {
    void (^reply)(NSString *) = self.authReply;
    self.authReply = nil;
    for (UITextField *field in self.authAlert.textFields) field.text = nil;
    self.authAlert = nil;
    if (!reply) return;
    NSData *data = values ? [NSJSONSerialization dataWithJSONObject:values options:0 error:nil] : nil;
    reply(data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil);
}

- (void)requestBloomSignAuthentication:(NSString *)prompt reply:(void (^)(NSString *))reply {
    [self presentBloomSignPrompt:prompt reply:reply remaining:6];
}

- (void)presentBloomSignPrompt:(NSString *)prompt reply:(void (^)(NSString *))reply remaining:(NSUInteger)remaining {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.done || !self.sent || self.authReply || (![self.operation isEqualToString:@"account-login"] && ![self.operation hasPrefix:@"certificate-file:"]) ||
            UIApplication.sharedApplication.applicationState != UIApplicationStateActive || prompt.length > 20000) { reply(nil); return; }
        NSData *data = [prompt dataUsingEncoding:NSUTF8StringEncoding];
        id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if (![obj isKindOfClass:NSDictionary.class]) { reply(nil); return; }
        NSString *kind = obj[@"kind"];
        NSArray *labels = obj[@"labels"];
        if (![kind isKindOfClass:NSString.class] || ![labels isKindOfClass:NSArray.class] || labels.count > 30) { reply(nil); return; }
        for (id label in labels) if (![label isKindOfClass:NSString.class] || [label length] > 512) { reply(nil); return; }
        UIViewController *presenter = nil;
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:UIWindowScene.class] || scene.activationState != UISceneActivationStateForegroundActive) continue;
            for (UIWindow *window in ((UIWindowScene *)scene).windows) {
                if (window.isKeyWindow) { presenter = window.rootViewController; break; }
            }
        }
        while (presenter.presentedViewController) presenter = presenter.presentedViewController;
        // A reply can arrive before the previous alert has finished dismissing.
        // Defer only local presentation. Never repeat a reply or an engine call.
        if (remaining && [presenter isKindOfClass:UIAlertController.class]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                [self presentBloomSignPrompt:prompt reply:reply remaining:remaining - 1];
            });
            return;
        }
        if (!presenter.view.window || [presenter isKindOfClass:UIAlertController.class]) { reply(nil); return; }
        BOOL creds = [kind isEqualToString:@"credentials"], code = [kind isEqualToString:@"code"];
        BOOL certImport = [kind isEqualToString:@"certificate-import-password"], certExport = [kind isEqualToString:@"certificate-export-password"];
        BOOL certPassword = certImport || certExport;
        if (certPassword != [self.operation hasPrefix:@"certificate-file:"]) { reply(nil); return; }
        BOOL delivery = [kind isEqualToString:@"delivery"];
        BOOL phonePick = [kind isEqualToString:@"delivery-phone"];
        BOOL choice = [@[@"team", @"delivery", @"delivery-phone", @"certificate"] containsObject:kind];
        NSString *title = creds ? @"BloomSign · Cuenta Apple" : code ? @"BloomSign · Verificación de Apple" : @"BloomSign";
        NSString *message = nil;
        NSNumber *preferred = [obj[@"preferred"] isKindOfClass:NSNumber.class] ? obj[@"preferred"] : nil;
        BOOL reauth = [kind isEqualToString:@"login-reauth"];
        BOOL notice = reauth || [kind isEqualToString:@"login-notice"];
        BOOL options = [kind isEqualToString:@"login-options"];
        if (options) {
            if (labels.count < 2 || labels.count > 4 || ![self.operation isEqualToString:@"account-login"]) { reply(nil); return; }
            title = @"Anisette";
            message = labels.firstObject;
            labels = [labels subarrayWithRange:NSMakeRange(1, labels.count - 1)];
            choice = YES;
        }
        else if (notice) {
            if (labels.count != 1 || ![self.operation isEqualToString:@"account-login"]) { reply(nil); return; }
            message = labels.firstObject;
        }
        else if (delivery) {
            if (labels.count != 3 || ![self.operation isEqualToString:@"account-login"]) { reply(nil); return; }
            title = @"Método de verificación / Verification Method";
            message = @"¿Cómo quieres recibir el código de verificación? / How would you like to receive your verification code?";
        }
        else if (phonePick) {
            if (labels.count < 2 || labels.count > 10 || ![self.operation isEqualToString:@"account-login"]) { reply(nil); return; }
            title = @"Número de teléfono / Phone number";
            message = @"Elige el número que recibirá el código. / Choose the number that will receive the code.";
        }
        else if ([kind isEqualToString:@"repair"]) message = @"Apple requiere reparar tu cuenta. Completa la verificación en los ajustes de Apple y vuelve a intentar.";
        else if ([kind isEqualToString:@"resign"]) message = @"La firma de BloomBox necesita revisión. Usa el actualizador original antes de continuar.";
        else if (certPassword) message = certExport ? @"Elige una contraseña nueva de al menos 12 caracteres para proteger el archivo exportado. / Choose a new password of at least 12 characters." : @"Introduce la contraseña de tu certificado. Si no tiene, deja el campo vacío. / Enter your certificate password.";
        else if (!creds && !code && !choice) { reply(nil); return; }
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
        self.authAlert = alert;
        self.authReply = reply;
        __weak typeof(self) weakSelf = self;
        if (notice) {
            NSString *lang = NSLocale.preferredLanguages.firstObject;
            NSString *actionTitle = !reauth ? @"OK" : [lang hasPrefix:@"es"] ? @"Iniciar sesión" :
                [lang hasPrefix:@"pt"] ? @"Iniciar sessão" : @"Sign in";
            [alert addAction:[UIAlertAction actionWithTitle:actionTitle style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                [weakSelf finishAuthPrompt:@[@"confirm"]];
            }]];
        } else if (creds || code || certPassword) {
            [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
                field.placeholder = certPassword ? @"Contraseña del certificado / Certificate password" : creds ? @"Apple ID" : @"Código de 6 dígitos / 6-digit code";
                field.secureTextEntry = certPassword;
                field.autocapitalizationType = UITextAutocapitalizationTypeNone;
                field.autocorrectionType = UITextAutocorrectionTypeNo;
                field.keyboardType = certPassword ? UIKeyboardTypeDefault : creds ? UIKeyboardTypeEmailAddress : UIKeyboardTypeNumberPad;
                field.textContentType = certPassword ? UITextContentTypePassword : creds ? UITextContentTypeUsername : UITextContentTypeOneTimeCode;
            }];
            if (creds) [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
                field.placeholder = @"Contraseña / Password";
                field.secureTextEntry = YES;
                field.textContentType = UITextContentTypePassword;
            }];
            [alert addAction:[UIAlertAction actionWithTitle:@"Continuar / Continue" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                BloomSignNativeHost *session = weakSelf;
                NSArray *fields = session.authAlert.textFields;
                NSString *first = [fields.firstObject text] ?: @"";
                NSString *second = creds ? ([fields.lastObject text] ?: @"") : @"";
                [session finishAuthPrompt:creds ? @[first, second] : @[first]];
            }]];
        } else if (choice) {
            NSMutableArray<UIAlertAction *> *methodActions = [NSMutableArray array];
            for (NSUInteger index = 0; index < labels.count; index++) {
                UIAlertAction *action = [UIAlertAction actionWithTitle:labels[index] style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                    [weakSelf finishAuthPrompt:@[[NSString stringWithFormat:@"%lu", (unsigned long)index]]];
                }];
                [alert addAction:action];
                [methodActions addObject:action];
            }
            if (delivery && preferred && preferred.unsignedIntegerValue < methodActions.count) {
                alert.preferredAction = methodActions[preferred.unsignedIntegerValue];
            }
        }
        if (!notice || reauth) {
            NSString *lang = NSLocale.preferredLanguages.firstObject;
            NSString *cancel = !reauth && !options ? @"Cancelar / Cancel" : ([lang hasPrefix:@"pt"] || [lang hasPrefix:@"es"]) ? @"Cancelar" : @"Cancel";
            [alert addAction:[UIAlertAction actionWithTitle:cancel style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
                [weakSelf finishAuthPrompt:nil];
            }]];
        }
        [presenter presentViewController:alert animated:YES completion:nil];
    });
}

- (void)end:(NSString *)error {
    if (self.done) return;
    self.done = YES;
    [self.authAlert dismissViewControllerAnimated:NO completion:nil];
    [self finishAuthPrompt:nil];
    [self.connection invalidate];
    [self.listener invalidate];
    // This is the dedicated extension instance opened by this operation.
    // Never kill the host app or an unrelated guest.
    [self.extension _kill:15];
    self.connection = nil;
    self.listener = nil;
    self.extension = nil;
    if (self.lockFD >= 0) { flock(self.lockFD, LOCK_UN); close(self.lockFD); self.lockFD = -1; }
    void (^completion)(NSString *) = self.completion;
    self.completion = nil;
    self.progress = nil;
    if (active == self) active = nil;
    if (completion) completion(error);
}
@end
