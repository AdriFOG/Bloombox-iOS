//
//  VirtualWindowsHostView.m
//  LiveContainer
//
//  Created by Duy Tran on 22/2/26.
//
#import "DecoratedAppSceneViewController.h"
#import "VirtualWindowsHostView.h"

@implementation VirtualWindowsHostView {
    BOOL _bloomCoverageUpdateScheduled;
    BOOL _bloomLastReportedCoverage;
}
- (instancetype)init {
    CGRect frame = ((UIWindowScene *)UIApplication.sharedApplication.connectedScenes.anyObject).keyWindow.bounds;
    self = [super initWithFrame:frame];
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.shouldForwardTapAction = YES;
    return self;
}
- (BOOL)bloomBoxLauncherCovered {
    if (!self.window || self.hidden) return NO;
    for (UIView *surface in self.subviews) {
        if (surface.hidden || surface.alpha < 0.01) continue;
        id delegate = surface._viewDelegate;
        if ([delegate isKindOfClass:DecoratedAppSceneViewController.class] &&
            ((DecoratedAppSceneViewController *)delegate).isMaximized) return YES;
    }
    return NO;
}

- (void)scheduleBloomBoxCoverageUpdate {
    if (_bloomCoverageUpdateScheduled) return;
    _bloomCoverageUpdateScheduled = YES;
    // Read after the hierarchy or transition state is updated. Coalesce close,
    // reopen and minimization events; no timer or continuous view inspection.
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_bloomCoverageUpdateScheduled = NO;
        BOOL covered = self.bloomBoxLauncherCovered;
        if (covered == self->_bloomLastReportedCoverage) return;
        self->_bloomLastReportedCoverage = covered;
        [[NSNotificationCenter defaultCenter] postNotificationName:@"BloomBox.VirtualGuest.CoverageChanged" object:self];
    });
}

- (void)didAddSubview:(UIView *)subview {
    [super didAddSubview:subview];
    [self scheduleBloomBoxCoverageUpdate];
}

- (void)willRemoveSubview:(UIView *)subview {
    [super willRemoveSubview:subview];
    [self scheduleBloomBoxCoverageUpdate];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self scheduleBloomBoxCoverageUpdate];
}

- (BOOL)handleStatusBarTapAction:(UIAction *)action {
    if(!self.shouldForwardTapAction) return NO;
    // grab the frontmost app window, if it's visible pass this event to it
    UIView *frontmostView = self.subviews.lastObject;
    if(!frontmostView.hidden) {
        DecoratedAppSceneViewController *decoratedVC = (id)frontmostView._viewDelegate;
        [decoratedVC.appSceneVC handleStatusBarTapAction:action];
    }
    return !frontmostView.hidden;
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView* hitView = [super hitTest:point withEvent:event];
    if(hitView == self) {
        self.shouldForwardTapAction = NO;
        return nil;
    } else {
        self.shouldForwardTapAction = YES;
        return hitView;
    }
}
@end
