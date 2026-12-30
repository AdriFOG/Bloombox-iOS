#import "BBFirmas.h"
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

- (void)finishPanel {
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
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf finishPanel]; });
    }];
    NSExtensionItem *item = [NSExtensionItem new];
    item.userInfo = @{@"BloomDestination": self.route ?: @"panel"};
    item.attachments = @[self.ticket];
    // Send the selected copy only to our own extension. The system share
    // fallback receives just the inert ticket, never a file or capability.
    NSURL *file = self.package;
    if (file.isFileURL && [file.pathExtension.lowercaseString isEqualToString:@"ipa"]) {
        NSItemProvider *archive = [NSItemProvider new];
        [archive registerFileRepresentationForTypeIdentifier:@"com.bloombox.ipa-archive"
                                                  fileOptions:0
                                                   visibility:NSItemProviderRepresentationVisibilityAll
                                                  loadHandler:^NSProgress *(void (^complete)(NSURL *, BOOL, NSError *)) {
            complete(file, NO, nil);
            return nil;
        }];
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
