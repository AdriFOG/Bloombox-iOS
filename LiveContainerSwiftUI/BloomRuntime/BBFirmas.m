#import "BBFirmas.h"
#import "../Utilities/LCUtils.h"
#import "../../LiveContainer/LCSharedUtils.h"
#import "../../LiveContainer/FoundationPrivate.h"

// LiveContainer already uses NSExtension. Request a remote view, never a
// background signing command. The system activity picker is the alternative.
@interface NSExtension (BloomBari)
- (void)instantiateViewControllerWithInputItems:(NSArray *)items
                             connectionHandler:(void (^)(NSUUID *, UIViewController *, NSError *))handler;
- (void)setRequestCompletionBlock:(void (^)(NSUUID *, NSArray *))completion;
@end

@interface BBFirmasPanel : UIViewController
@property(nonatomic, strong) NSExtension *service;
@property(nonatomic, strong) NSItemProvider *ticket;
@property(nonatomic, copy) NSString *route;
@property(nonatomic, copy) NSURL *package;
@property(nonatomic, copy) NSString *request;
@property(nonatomic, strong) NSURL *proof;
@property(nonatomic) BOOL started;
@property(nonatomic) BOOL resolved;
@end

@implementation BBFirmasPanel
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.title = @"BloomBox · Firmas";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(finishPanel)];
    self.ticket = [[NSItemProvider alloc] initWithItem:[NSData dataWithBytes:"BB" length:2]
                                       typeIdentifier:@"com.adrifog.bloombox.firmas"];
}

- (void)clearProof {
    if (self.proof) [NSFileManager.defaultManager removeItemAtURL:self.proof error:nil];
    self.proof = nil;
}

- (void)dealloc {
    if (_proof) [NSFileManager.defaultManager removeItemAtURL:_proof error:nil];
}

- (void)receiveItems:(NSArray *)items {
    [self clearProof];
    NSExtensionItem *item = items.firstObject;
    if (!self.request || ![item isKindOfClass:NSExtensionItem.class] ||
        ![self.request isEqual:item.userInfo[@"BBRequest"]]) {
        [self finishPanel];
        return;
    }
    self.request = nil;
    NSData *data = item.userInfo[@"BBIdentity"];
    if (![data isKindOfClass:NSData.class] || !data.length || data.length > 1000000) {
        [self finishPanel];
        return;
    }
    NSString *password = item.userInfo[@"BBPassword"];
    if ([password isKindOfClass:NSString.class]) {
        [self importData:data password:password];
        return;
    }
    [self requestPasswordForData:data];
}

- (void)requestPasswordForData:(NSData *)data {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Vincular JITLess"
        message:@"Escribe la contraseña temporal que mostró BariStore." preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.secureTextEntry = YES;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    __weak UIAlertController *prompt = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancelar" style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
        [self finishPanel];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Vincular" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *secret = prompt.textFields.firstObject.text;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 400*NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            [self importData:data password:secret];
        });
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)importData:(NSData *)data password:(NSString *)password {
    BOOL saved = [LCUtils saveBariIdentity:data password:password];
    if (saved) [NSNotificationCenter.defaultCenter postNotificationName:@"BBJITLessLinked" object:nil];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:saved ? @"JITLess vinculado" : @"No se pudo vincular"
        message:saved ? @"Abre una app invitada para probar la firma. El llavero puede pedir Face ID o tu código."
                      : @"Revisa la contraseña, el equipo de Apple y si ya hay un certificado en Ajustes → Seguridad. No se sustituyó ningún certificado."
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Aceptar" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self finishPanel];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)finishPanel {
    [self clearProof];
    self.resolved = YES;
    [self.navigationController dismissViewControllerAnimated:YES completion:nil];
}

- (void)picker {
    UIActivityItemsConfiguration *config = [[UIActivityItemsConfiguration alloc] initWithItemProviders:@[self.ticket]];
    UIActivityViewController *chooser = [[UIActivityViewController alloc] initWithActivityItemsConfiguration:config];
    chooser.popoverPresentationController.sourceView = self.view;
    chooser.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
    [self presentViewController:chooser animated:YES completion:nil];
}

- (void)fallback {
    if (self.resolved) return;
    self.resolved = YES;
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.titleLabel.numberOfLines = 0;
    button.titleLabel.textAlignment = NSTextAlignmentCenter;
    NSString *title = self.package ? @"Elige «BloomBox • Firmas» en Compartir y selecciona de nuevo la IPA dentro del panel." : @"Elegir «BloomBox • Firmas» en Compartir";
    [button setTitle:title forState:UIControlStateNormal];
    button.frame = self.view.bounds;
    button.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [button addTarget:self action:@selector(picker) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:button];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.started) return;
    self.started = YES;
    NSURL *url = [NSBundle.mainBundle.builtInPlugInsURL URLByAppendingPathComponent:@"BloomBari.appex"];
    NSString *identifier = [NSBundle bundleWithURL:url].bundleIdentifier;
    if (!identifier.length) {
        UILabel *label = [[UILabel alloc] initWithFrame:CGRectInset(self.view.bounds, 24, 0)];
        label.numberOfLines = 0;
        label.textAlignment = NSTextAlignmentCenter;
        label.text = @"Falta la extensión de firmas. Vuelve a instalar esta edición conservando BloomBari.appex.";
        [self.view addSubview:label];
        return;
    }
    self.service = [NSExtension extensionWithIdentifier:identifier error:NULL];
    if (![self.service respondsToSelector:@selector(instantiateViewControllerWithInputItems:connectionHandler:)]) {
        [self fallback];
        return;
    }
    __weak BBFirmasPanel *weakSelf = self;
    [self.service setRequestCancellationBlock:^(NSUUID *uuid, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf finishPanel]; });
    }];
    [self.service setRequestInterruptionBlock:^(NSUUID *uuid) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf finishPanel]; });
    }];
    [self.service setRequestCompletionBlock:^(NSUUID *uuid, NSArray *items) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf receiveItems:items]; });
    }];
    NSExtensionItem *item = [NSExtensionItem new];
    NSMutableDictionary *input = [@{@"BloomDestination": self.route ?: @"panel"} mutableCopy];
    if ([[NSUserDefaults.standardUserDefaults stringForKey:@"BloomBox.Signing.Provider.v1"] isEqual:@"bari"] &&
        !LCSharedUtils.hasBariJITLess && !LCUtils.certificateData && !NSUserDefaults.lcGuestAppId &&
        !NSUserDefaults.isLiveProcess && !NSUserDefaults.isSideStore) {
        self.request = NSUUID.UUID.UUIDString;
        input[@"BBRequest"] = self.request;
        NSString *group = LCSharedUtils.appGroupID;
        if ([group hasPrefix:@"group."]) {
            NSURL *base = [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:group];
            NSURL *proof = [base URLByAppendingPathComponent:[@".bb-" stringByAppendingString:self.request]];
            if (proof && [[self.request dataUsingEncoding:NSUTF8StringEncoding] writeToURL:proof
                options:NSDataWritingWithoutOverwriting|NSDataWritingFileProtectionComplete error:nil]) {
                self.proof = proof;
                input[@"BBGroup"] = group;
            }
        }
    }
    item.userInfo = input;
    item.attachments = @[self.ticket];
    // Send the selected copy only to our own extension. The system share
    // fallback receives just the inert ticket, never a file or capability.
    NSURL *file = self.package;
    if (file.isFileURL && [file.pathExtension.lowercaseString isEqualToString:@"ipa"]) {
        NSItemProvider *archive = [NSItemProvider new];
        archive.suggestedName = @"BloomBox.ipa";
        [archive registerFileRepresentationForTypeIdentifier:@"com.bloombox.ipa-archive"
                                                  fileOptions:0
                                                   visibility:NSItemProviderRepresentationVisibilityAll
                                                  loadHandler:^NSProgress *(void (^complete)(NSURL *, BOOL, NSError *)) {
            complete(file, NO, nil);
            return nil;
        }];
        // Some providers cannot vend a temporary URL across the extension boundary.
        // Keep larger archives on the streaming path to limit extension memory.
        NSNumber *length = nil;
        [file getResourceValue:&length forKey:NSURLFileSizeKey error:nil];
        if (length.longLongValue > 0 && length.longLongValue <= 24 * 1024 * 1024) {
            [archive registerDataRepresentationForTypeIdentifier:@"com.bloombox.ipa-bytes"
                visibility:NSItemProviderRepresentationVisibilityAll
                loadHandler:^NSProgress *(void (^complete)(NSData *, NSError *)) {
                    NSError *error = nil;
                    NSData *data = [NSData dataWithContentsOfURL:file options:NSDataReadingMappedIfSafe error:&error];
                    complete(data, error);
                    return nil;
                }];
        }
        item.attachments = @[self.ticket, archive];
    }
    [self.service instantiateViewControllerWithInputItems:@[item] connectionHandler:^(NSUUID *uuid, UIViewController *remote, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            BBFirmasPanel *panel = weakSelf;
            if (!panel || panel.resolved || !panel.view.window) return;
            if (error || !remote) { [panel fallback]; return; }
            panel.resolved = YES;
            [panel.navigationController setNavigationBarHidden:YES animated:NO];
            [panel addChildViewController:remote];
            remote.view.frame = panel.view.bounds;
            remote.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [panel.view addSubview:remote.view];
            [remote didMoveToParentViewController:panel];
        });
    }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10*NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [weakSelf fallback]; });
}
@end

@implementation BBFirmas
+ (UIViewController *)panelForRoute:(NSString *)route package:(NSURL *)package {
    BBFirmasPanel *panel = [BBFirmasPanel new];
    panel.route = route;
    panel.package = package;
    return [[UINavigationController alloc] initWithRootViewController:panel];
}
@end
