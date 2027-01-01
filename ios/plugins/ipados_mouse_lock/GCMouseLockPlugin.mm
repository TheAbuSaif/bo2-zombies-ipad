// Native iPadOS mouse-lock & ProMotion 120 Hz plugin for Godot 4.8-stable:
//   1. Installs prefersPointerLocked / childViewControllerForPointerLock on the Godot
//      UIWindow's rootViewController (SwiftUI UIHostingController) and GDTViewController.
//   2. Reads raw relative deltas, button mask, and scroll from all GCMouse devices.
//   3. Fixes post-app-switch pointer lock on iPadOS 18/26+:
//        - Eliminates NO->YES self-sabotage pulses on every click/retry.
//        - Synchronously requests pointer lock inside a non-blocking window gesture
//          recognizer (so UIKit sees a live user-interaction event after app switch).
//        - Syncs live UIWindowScene.pointerLockState.isLocked and re-binds GCMouse
//          instances cleanly after foreground activation.
//        - Exposes live fullscreen + BackBoardServices lock diagnostics to Godot.
//   4. Exposes runtime CADisplayLink / GDTView preferred FPS control for ProMotion 120 Hz.
//
// Built with zero godot-cpp / SCons dependency using only Godot 4.8's dumped gdextension_interface.h.

#import <GameController/GameController.h>
#import <QuartzCore/QuartzCore.h>
#import <TargetConditionals.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <os/lock.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#include "gdextension_interface.h"

namespace {

struct OpaqueStringName {
	alignas(8) uint8_t data[8];
};

struct OpaqueString {
	alignas(8) uint8_t data[8];
};

struct GodotVector2 {
	float x;
	float y;
};

static os_unfair_lock g_lock = OS_UNFAIR_LOCK_INIT;
static float g_delta_x = 0.0f;
static float g_delta_y = 0.0f;
static float g_scroll_y = 0.0f;
static int64_t g_button_mask = 0;
static BOOL g_pointer_lock_requested = NO;
static BOOL g_force_unlock_pulse = NO;
static BOOL g_os_pointer_locked = NO;
static BOOL g_mouse_connected = NO;
static BOOL g_window_fullscreen = YES;
static int g_mouse_count = 0;
static uint64_t g_lock_request_gen = 0;
static uint64_t g_prefers_query_count = 0;
static uint64_t g_gcmouse_event_count = 0;
static uint64_t g_user_click_reasserts = 0;
static int g_scene_state = 0; // 0=FGActive, 1=FGInactive, 2=BG, 3=Unattached

static BOOL ipados_prefers_pointer_locked(id /*self*/, SEL /*_cmd*/) {
	os_unfair_lock_lock(&g_lock);
	g_prefers_query_count += 1;
	BOOL requested = g_pointer_lock_requested && !g_force_unlock_pulse;
	os_unfair_lock_unlock(&g_lock);
	return requested;
}

static UIViewController *ipados_child_vc_for_pointer_lock(id /*self*/, SEL /*_cmd*/) {
	// Return nil so UIKit queries rootViewController.prefersPointerLocked directly,
	// bypassing SwiftUI UIHostingController's non-delegating default.
	return nil;
}

static void install_method_override(Class cls, SEL sel, IMP imp, const char *types) {
	if (!cls) {
		return;
	}
	if (!class_addMethod(cls, sel, imp, types)) {
		Method existing = class_getInstanceMethod(cls, sel);
		if (existing && method_getImplementation(existing) != imp) {
			method_setImplementation(existing, imp);
		}
	}
}

static UIViewController *find_godot_vc(UIViewController *root) {
	if (!root) {
		return nil;
	}
	NSString *clsName = NSStringFromClass([root class]);
	if ([clsName containsString:@"GDTViewController"] || [clsName containsString:@"GodotViewController"]) {
		return root;
	}
	for (UIViewController *child in root.childViewControllers) {
		UIViewController *found = find_godot_vc(child);
		if (found) {
			return found;
		}
	}
	return nil;
}

static UIWindowScene *find_active_window_scene(void) {
	UIScene *foregroundInactive = nil;
	UIScene *fallback = nil;
	for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
		if (![scene isKindOfClass:[UIWindowScene class]]) {
			continue;
		}
		if (scene.activationState == UISceneActivationStateForegroundActive) {
			return (UIWindowScene *)scene;
		}
		if (scene.activationState == UISceneActivationStateForegroundInactive && !foregroundInactive) {
			foregroundInactive = scene;
		}
		if (!fallback) {
			fallback = scene;
		}
	}
	return (UIWindowScene *)(foregroundInactive ? foregroundInactive : fallback);
}

static UIWindow *find_godot_window(UIWindowScene *scene) {
	if (!scene) {
		return nil;
	}
	UIWindow *godot_key = nil;
	UIWindow *godot_visible = nil;
	UIWindow *godot_any = nil;
	UIWindow *normal_key = nil;
	UIWindow *normal_visible = nil;

	for (UIWindow *win in scene.windows) {
		BOOL has_godot = (find_godot_vc(win.rootViewController) != nil);
		if (has_godot) {
			if (win.isKeyWindow && !win.isHidden) {
				godot_key = win;
				break;
			}
			if (!win.isHidden && !godot_visible) {
				godot_visible = win;
			}
			if (!godot_any) {
				godot_any = win;
			}
		}
		if (win.windowLevel == UIWindowLevelNormal) {
			if (win.isKeyWindow && !normal_key) {
				normal_key = win;
			}
			if (!win.isHidden && !normal_visible) {
				normal_visible = win;
			}
		}
	}

	if (godot_key) {
		return godot_key;
	}
	if (godot_visible) {
		return godot_visible;
	}
	if (godot_any) {
		return godot_any;
	}
	if (normal_key) {
		return normal_key;
	}
	if (normal_visible) {
		return normal_visible;
	}
	return scene.windows.firstObject;
}

static BOOL check_window_is_fullscreen(UIWindowScene *scene, UIWindow *win) {
	if (!scene || !win) {
		return YES;
	}
	CGRect screenBounds = scene.screen.bounds;
	CGRect winBounds = win.bounds;
	CGFloat dw = fabs(screenBounds.size.width - winBounds.size.width);
	CGFloat dh = fabs(screenBounds.size.height - winBounds.size.height);
	CGFloat dwSwap = fabs(screenBounds.size.width - winBounds.size.height);
	CGFloat dhSwap = fabs(screenBounds.size.height - winBounds.size.width);
	return (dw <= 6.0 && dh <= 6.0) || (dwSwap <= 6.0 && dhSwap <= 6.0);
}

static void set_button_bit(int64_t bit, BOOL pressed) {
	os_unfair_lock_lock(&g_lock);
	if (pressed) {
		g_button_mask |= (1LL << bit);
	} else {
		g_button_mask &= ~(1LL << bit);
	}
	os_unfair_lock_unlock(&g_lock);
}

static void attach_mouse_handlers(GCMouse *mouse) {
	if (!mouse || !mouse.mouseInput) {
		return;
	}
	GCMouseInput *input = mouse.mouseInput;

	input.mouseMovedHandler = ^(GCMouseInput * /*mi*/, float deltaX, float deltaY) {
		os_unfair_lock_lock(&g_lock);
		g_mouse_connected = YES;
		g_gcmouse_event_count += 1;
		if (g_pointer_lock_requested) {
			// GCMouse +deltaY is UP; Godot relative mouse +y is DOWN.
			g_delta_x += deltaX;
			g_delta_y += -deltaY;
		}
		os_unfair_lock_unlock(&g_lock);
	};

	input.leftButton.pressedChangedHandler = ^(GCControllerButtonInput * /*btn*/, float /*val*/, BOOL pressed) {
		set_button_bit(0, pressed);
	};

	input.rightButton.pressedChangedHandler = ^(GCControllerButtonInput * /*btn*/, float /*val*/, BOOL pressed) {
		set_button_bit(1, pressed);
	};

	if (input.middleButton) {
		input.middleButton.pressedChangedHandler = ^(GCControllerButtonInput * /*btn*/, float /*val*/, BOOL pressed) {
			set_button_bit(2, pressed);
		};
	}

	if (input.scroll) {
		input.scroll.yAxis.valueChangedHandler = nil;
		input.scroll.valueChangedHandler = ^(GCControllerDirectionPad * /*dpad*/, float xValue, float yValue) {
			float delta = (fabsf(yValue) >= fabsf(xValue)) ? yValue : xValue;
			if (fabsf(delta) > 0.001f) {
				os_unfair_lock_lock(&g_lock);
				if (g_pointer_lock_requested) {
					g_scroll_y += delta;
				}
				os_unfair_lock_unlock(&g_lock);
			}
		};
	}
}

} // namespace

// Non-blocking gesture recognizer that fires synchronously inside UIKit's live
// user-interaction event (mouse click / touch began). On iPadOS 18/26+, calling
// setNeedsUpdateOfPrefersPointerLocked synchronously during a user click inside
// the foreground window satisfies UIKit's post-app-switch focus/gesture gate.
@interface IPadOSClickLockRecognizer : UIGestureRecognizer
@property(nonatomic, copy) void (^onPointerInteractionBegan)(void);
@end

@implementation IPadOSClickLockRecognizer

- (instancetype)initWithCallback:(void (^)(void))callback {
	self = [super initWithTarget:nil action:nil];
	if (self) {
		_onPointerInteractionBegan = [callback copy];
		self.cancelsTouchesInView = NO;
		self.delaysTouchesBegan = NO;
		self.delaysTouchesEnded = NO;
		self.requiresExclusiveTouchType = NO;
		if (@available(iOS 13.4, *)) {
			self.allowedTouchTypes = @[ @(UITouchTypeDirect), @(UITouchTypeIndirect), @(UITouchTypeIndirectPointer) ];
		}
	}
	return self;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
	[super touchesBegan:touches withEvent:event];
	if (self.onPointerInteractionBegan) {
		self.onPointerInteractionBegan();
	}
	self.state = UIGestureRecognizerStateFailed;
}

- (void)pressesBegan:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
	[super pressesBegan:presses withEvent:event];
	self.state = UIGestureRecognizerStateFailed;
}

- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)preventedGestureRecognizer {
	(void)preventedGestureRecognizer;
	return NO;
}

- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)preventingGestureRecognizer {
	(void)preventingGestureRecognizer;
	return NO;
}

@end

@interface IPadOSMouseLockController : NSObject <UIGestureRecognizerDelegate>
@property(nonatomic, assign) BOOL observersInstalled;
@property(nonatomic, weak) UIWindow *hookedWindow;
+ (instancetype)shared;
- (void)start;
- (void)stop;
- (void)installHooksOnMainThread;
- (void)installWindowRecognizers:(UIWindow *)window;
- (void)syncSceneStateOnMainThread;
- (void)applyPointerLockDirectOnMainThread;
- (void)runSingleRecoveryPulseForGeneration:(uint64_t)gen;
- (void)setPointerLocked:(BOOL)locked;
- (void)reassertPointerLock;
- (void)setPreferredFPS:(int)fps;
@end

@implementation IPadOSMouseLockController

+ (instancetype)shared {
	static IPadOSMouseLockController *instance = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		instance = [[IPadOSMouseLockController alloc] init];
	});
	return instance;
}

- (void)start {
	if (self.observersInstalled) {
		return;
	}
	self.observersInstalled = YES;

	NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
	[nc addObserver:self selector:@selector(handleMouseDidConnect:) name:GCMouseDidConnectNotification object:nil];
	[nc addObserver:self selector:@selector(handleMouseDidDisconnect:) name:GCMouseDidDisconnectNotification object:nil];
	[nc addObserver:self selector:@selector(handlePointerLockDidChange:) name:UIPointerLockStateDidChangeNotification object:nil];
	[nc addObserver:self selector:@selector(handleWillDeactivate:) name:UISceneWillDeactivateNotification object:nil];
	[nc addObserver:self selector:@selector(handleWillDeactivate:) name:UIApplicationWillResignActiveNotification object:nil];
	[nc addObserver:self selector:@selector(handleWillDeactivate:) name:UISceneDidEnterBackgroundNotification object:nil];
	[nc addObserver:self selector:@selector(handleDidActivate:) name:UISceneDidActivateNotification object:nil];
	[nc addObserver:self selector:@selector(handleDidActivate:) name:UIApplicationDidBecomeActiveNotification object:nil];
	[nc addObserver:self selector:@selector(handleWindowBecameKey:) name:UIWindowDidBecomeKeyNotification object:nil];

	[self refreshConnectedMice];

	dispatch_async(dispatch_get_main_queue(), ^{
		[self installHooksOnMainThread];
		[self syncSceneStateOnMainThread];
	});
}

- (void)stop {
	if (!self.observersInstalled) {
		return;
	}
	self.observersInstalled = NO;
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)refreshConnectedMice {
	NSArray<GCMouse *> *mice = [GCMouse mice];
	int count = (int)mice.count;
	if (count == 0 && GCMouse.current != nil) {
		count = 1;
	}
	BOOL hasMouse = (count > 0);

	os_unfair_lock_lock(&g_lock);
	g_mouse_connected = hasMouse;
	g_mouse_count = count;
	if (!hasMouse) {
		g_button_mask = 0;
	}
	os_unfair_lock_unlock(&g_lock);

	for (GCMouse *mouse in mice) {
		attach_mouse_handlers(mouse);
	}
	if (GCMouse.current) {
		attach_mouse_handlers(GCMouse.current);
	}
}

- (void)handleMouseDidConnect:(NSNotification *)notification {
	GCMouse *mouse = (GCMouse *)notification.object;
	attach_mouse_handlers(mouse);
	[self refreshConnectedMice];
	[self reassertPointerLock];
}

- (void)handleMouseDidDisconnect:(NSNotification *)unused {
	(void)unused;
	[self refreshConnectedMice];
}

- (void)handleWillDeactivate:(NSNotification *)unused {
	(void)unused;
	os_unfair_lock_lock(&g_lock);
	g_lock_request_gen += 1;
	g_pointer_lock_requested = NO;
	g_force_unlock_pulse = NO;
	g_os_pointer_locked = NO;
	g_delta_x = 0.0f;
	g_delta_y = 0.0f;
	g_scroll_y = 0.0f;
	g_button_mask = 0;
	g_scene_state = 1;
	os_unfair_lock_unlock(&g_lock);

	void (^releaseBlock)(void) = ^{
		UIWindowScene *scene = find_active_window_scene();
		UIWindow *godotWindow = find_godot_window(scene);
		if (godotWindow && godotWindow.rootViewController) {
			[godotWindow.rootViewController setNeedsUpdateOfPrefersPointerLocked];
		}
	};
	if ([NSThread isMainThread]) {
		releaseBlock();
	} else {
		dispatch_async(dispatch_get_main_queue(), releaseBlock);
	}
}

- (void)handleDidActivate:(NSNotification *)unused {
	(void)unused;
	// Wait briefly for iPadOS app-switcher transition to finish settling before syncing
	// GCMouse, hooks, and UIKit baseline. Never force a NO->YES pulse mid-transition!
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 120 * (int64_t)NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
		[self refreshConnectedMice];
		[self installHooksOnMainThread];
		[self syncSceneStateOnMainThread];

		UIWindowScene *scene = find_active_window_scene();
		UIWindow *godotWindow = find_godot_window(scene);
		if (godotWindow && godotWindow.rootViewController) {
			// Ensure UIKit sees clean current preference (NO while on capture prompt, YES if locked).
			[godotWindow.rootViewController setNeedsUpdateOfPrefersPointerLocked];
		}
	});
}

- (void)handleWindowBecameKey:(NSNotification *)unused {
	(void)unused;
	dispatch_async(dispatch_get_main_queue(), ^{
		[self refreshConnectedMice];
		[self installHooksOnMainThread];
		[self syncSceneStateOnMainThread];
	});
}

- (void)handlePointerLockDidChange:(NSNotification *)notification {
	UIWindowScene *scene = nil;
	if ([notification.object isKindOfClass:[UIWindowScene class]]) {
		scene = (UIWindowScene *)notification.object;
	} else {
		scene = find_active_window_scene();
	}

	BOOL locked = (scene && scene.pointerLockState) ? scene.pointerLockState.isLocked : NO;

	os_unfair_lock_lock(&g_lock);
	BOOL wasLocked = g_os_pointer_locked;
	BOOL inPulse = g_force_unlock_pulse;
	g_os_pointer_locked = locked;
	if (!locked && wasLocked && g_pointer_lock_requested && !inPulse) {
		// System broke pointer lock (Cmd+Tab, App Switcher, Control Center, Stage Manager):
		// cleanly fall back to capture prompt so the user knows to click back in.
		g_pointer_lock_requested = NO;
		g_delta_x = 0.0f;
		g_delta_y = 0.0f;
		g_button_mask = 0;
	}
	os_unfair_lock_unlock(&g_lock);
}

- (void)syncSceneStateOnMainThread {
	UIWindowScene *scene = find_active_window_scene();
	UIWindow *win = find_godot_window(scene);
	BOOL locked = (scene && scene.pointerLockState) ? scene.pointerLockState.isLocked : NO;
	BOOL full = check_window_is_fullscreen(scene, win);
	int stateCode = 3;
	if (scene) {
		switch (scene.activationState) {
			case UISceneActivationStateForegroundActive:
				stateCode = 0;
				break;
			case UISceneActivationStateForegroundInactive:
				stateCode = 1;
				break;
			case UISceneActivationStateBackground:
				stateCode = 2;
				break;
			default:
				stateCode = 3;
				break;
		}
	}
	os_unfair_lock_lock(&g_lock);
	g_os_pointer_locked = locked;
	g_window_fullscreen = full;
	g_scene_state = stateCode;
	os_unfair_lock_unlock(&g_lock);
}

- (void)installHooksOnMainThread {
	UIWindowScene *scene = find_active_window_scene();
	UIWindow *godotWindow = find_godot_window(scene);
	if (!godotWindow || !godotWindow.rootViewController) {
		return;
	}

	// Only hook the Godot window's root VC (SwiftUI UIHostingController) and GDTViewController.
	// Never hook system alert/overlay VCs.
	UIViewController *rootVC = godotWindow.rootViewController;
	install_method_override([rootVC class], @selector(prefersPointerLocked), (IMP)ipados_prefers_pointer_locked, "B@:");
	install_method_override([rootVC class], @selector(childViewControllerForPointerLock), (IMP)ipados_child_vc_for_pointer_lock, "@@:");

	UIViewController *godotVC = find_godot_vc(rootVC);
	if (godotVC && [godotVC class] != [rootVC class]) {
		install_method_override([godotVC class], @selector(prefersPointerLocked), (IMP)ipados_prefers_pointer_locked, "B@:");
		install_method_override([godotVC class], @selector(childViewControllerForPointerLock), (IMP)ipados_child_vc_for_pointer_lock, "@@:");
	}

	[self installWindowRecognizers:godotWindow];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
	(void)gestureRecognizer;
	(void)otherGestureRecognizer;
	return YES;
}

- (void)installWindowRecognizers:(UIWindow *)window {
	if (!window || self.hookedWindow == window) {
		return;
	}
	self.hookedWindow = window;

	// 1. Indirect scroll recognizer (Magic Keyboard / mouse wheel fallback).
	UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleIndirectScroll:)];
	pan.delegate = self;
	pan.allowedTouchTypes = @[];
	if (@available(iOS 13.4, *)) {
		pan.allowedScrollTypesMask = UIScrollTypeMaskAll;
	}
	pan.cancelsTouchesInView = NO;
	pan.delaysTouchesBegan = NO;
	pan.delaysTouchesEnded = NO;
	[window addGestureRecognizer:pan];

	// 2. Synchronous user-click pointer-lock reassert recognizer.
	// Fires INSIDE UIKit's live click/tap event so iPadOS 18/26+ accepts pointer lock
	// immediately upon clicking back into the window after an app switch!
	__weak IPadOSMouseLockController *weakSelf = self;
	IPadOSClickLockRecognizer *clickRec = [[IPadOSClickLockRecognizer alloc] initWithCallback:^{
		IPadOSMouseLockController *strongSelf = weakSelf;
		if (!strongSelf) {
			return;
		}
		os_unfair_lock_lock(&g_lock);
		BOOL wantLock = g_pointer_lock_requested && !g_os_pointer_locked && !g_force_unlock_pulse;
		os_unfair_lock_unlock(&g_lock);
		if (wantLock) {
			os_unfair_lock_lock(&g_lock);
			g_user_click_reasserts += 1;
			os_unfair_lock_unlock(&g_lock);
			[strongSelf applyPointerLockDirectOnMainThread];
		}
	}];
	clickRec.delegate = self;
	[window addGestureRecognizer:clickRec];
}

- (void)handleIndirectScroll:(UIPanGestureRecognizer *)pan {
	if (!pan.view) {
		return;
	}
	CGPoint tr = [pan translationInView:pan.view];
	[pan setTranslation:CGPointZero inView:pan.view];
	double delta = (fabs(tr.y) >= fabs(tr.x)) ? tr.y : tr.x;
	if (fabs(delta) > 0.5) {
		os_unfair_lock_lock(&g_lock);
		if (g_pointer_lock_requested) {
			g_scroll_y += (float)(delta / 12.0);
		}
		os_unfair_lock_unlock(&g_lock);
	}
}

- (void)applyPointerLockDirectOnMainThread {
	[self refreshConnectedMice];
	[self installHooksOnMainThread];

	UIWindowScene *scene = find_active_window_scene();
	UIWindow *godotWindow = find_godot_window(scene);
	if (godotWindow) {
		if (!godotWindow.isKeyWindow) {
			[godotWindow makeKeyWindow];
		}
		if (godotWindow.rootViewController) {
			[godotWindow.rootViewController setNeedsUpdateOfPrefersPointerLocked];
		}
	}
	[self syncSceneStateOnMainThread];
}

- (void)runSingleRecoveryPulseForGeneration:(uint64_t)gen {
	// Only runs ONCE (380ms after a lock request) if UIKit still hasn't granted lock,
	// forcing a single clean NO -> 65ms -> YES state edge in BackBoardServices.
	os_unfair_lock_lock(&g_lock);
	BOOL needPulse = g_pointer_lock_requested && !g_os_pointer_locked && (g_lock_request_gen == gen);
	if (needPulse) {
		g_force_unlock_pulse = YES;
	}
	os_unfair_lock_unlock(&g_lock);
	if (!needPulse) {
		return;
	}

	UIWindowScene *scene = find_active_window_scene();
	UIWindow *godotWindow = find_godot_window(scene);
	if (godotWindow && godotWindow.rootViewController) {
		[godotWindow.rootViewController setNeedsUpdateOfPrefersPointerLocked];
	}

	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 65 * (int64_t)NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
		os_unfair_lock_lock(&g_lock);
		BOOL stillValid = g_pointer_lock_requested && (g_lock_request_gen == gen);
		g_force_unlock_pulse = NO;
		os_unfair_lock_unlock(&g_lock);
		if (stillValid) {
			[self applyPointerLockDirectOnMainThread];
		}
	});
}

- (void)setPointerLocked:(BOOL)locked {
	os_unfair_lock_lock(&g_lock);
	g_lock_request_gen += 1;
	uint64_t gen = g_lock_request_gen;
	g_pointer_lock_requested = locked;
	g_force_unlock_pulse = NO;
	g_delta_x = 0.0f;
	g_delta_y = 0.0f;
	g_scroll_y = 0.0f;
	if (!locked) {
		g_button_mask = 0;
	}
	os_unfair_lock_unlock(&g_lock);

	void (^applyNow)(void) = ^{
		// Apply DIRECTLY with prefersPointerLocked == YES (never NO first!).
		[self applyPointerLockDirectOnMainThread];
		if (locked) {
			// If OS lock is still NO after 380ms, try one clean recovery pulse + final re-check.
			dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 380 * (int64_t)NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
				[self syncSceneStateOnMainThread];
				[self runSingleRecoveryPulseForGeneration:gen];
			});
		}
	};

	if ([NSThread isMainThread]) {
		applyNow();
	} else {
		dispatch_async(dispatch_get_main_queue(), applyNow);
	}
}

- (void)reassertPointerLock {
	os_unfair_lock_lock(&g_lock);
	BOOL shouldUpdate = g_pointer_lock_requested && !g_os_pointer_locked && !g_force_unlock_pulse;
	uint64_t gen = 0;
	if (shouldUpdate) {
		g_lock_request_gen += 1;
		gen = g_lock_request_gen;
	}
	os_unfair_lock_unlock(&g_lock);
	if (!shouldUpdate) {
		return;
	}

	void (^reassertNow)(void) = ^{
		[self applyPointerLockDirectOnMainThread];
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 320 * (int64_t)NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
			[self syncSceneStateOnMainThread];
			[self runSingleRecoveryPulseForGeneration:gen];
		});
	};
	if ([NSThread isMainThread]) {
		reassertNow();
	} else {
		dispatch_async(dispatch_get_main_queue(), reassertNow);
	}
}

- (void)setPreferredFPS:(int)fps {
	int clamped = (fps >= 90) ? 120 : 60;
	dispatch_async(dispatch_get_main_queue(), ^{
		UIWindowScene *scene = find_active_window_scene();
		UIWindow *window = find_godot_window(scene);
		UIViewController *godotVC = find_godot_vc(window.rootViewController);
		if (!godotVC || !godotVC.view) {
			return;
		}
		@try {
			[godotVC.view setValue:@((float)clamped) forKey:@"preferredFrameRate"];
			id displayLink = [godotVC.view valueForKey:@"displayLink"];
			if ([displayLink isKindOfClass:[CADisplayLink class]]) {
				CADisplayLink *dl = (CADisplayLink *)displayLink;
				if (@available(iOS 15.0, *)) {
					float minRate = (clamped >= 120) ? 80.0f : 30.0f;
					dl.preferredFrameRateRange = CAFrameRateRangeMake(minRate, (float)clamped, (float)clamped);
				} else {
					dl.preferredFramesPerSecond = clamped;
				}
			}
		} @catch (NSException * /*ex*/) {
			// Ignore KVC mismatch if a future Godot version renames GDTView internals.
		}
	});
}

@end

// Godot .gdip plugin entry points (C++ linkage to match exported dummy.cpp).
void init_ipados_mouse_lock() {
	[[IPadOSMouseLockController shared] start];
}

void deinit_ipados_mouse_lock() {
	[[IPadOSMouseLockController shared] stop];
}

// ============================================================================
// Pure-C GDExtension Bridge (exposes GCMouseLock class to GDScript)
// ============================================================================
namespace {

static GDExtensionClassLibraryPtr g_library = nullptr;

static GDExtensionInterfaceStringNameNewWithUtf8Chars g_string_name_new = nullptr;
static GDExtensionInterfaceStringNewWithUtf8Chars g_string_new = nullptr;
static GDExtensionInterfaceGetVariantFromTypeConstructor g_get_from_variant = nullptr;
static GDExtensionInterfaceGetVariantToTypeConstructor g_get_to_variant = nullptr;
static GDExtensionInterfaceVariantGetPtrDestructor g_get_ptr_destructor = nullptr;
static GDExtensionInterfaceClassdbConstructObject2 g_construct_object2 = nullptr;
static GDExtensionInterfaceObjectSetInstance g_object_set_instance = nullptr;
static GDExtensionInterfaceClassdbRegisterExtensionClass4 g_register_class4 = nullptr;
static GDExtensionInterfaceClassdbRegisterExtensionClassMethod g_register_method = nullptr;
static GDExtensionInterfaceMemAlloc g_mem_alloc = nullptr;
static GDExtensionInterfaceMemFree g_mem_free = nullptr;

static GDExtensionVariantFromTypeConstructorFunc g_from_bool = nullptr;
static GDExtensionVariantFromTypeConstructorFunc g_from_int = nullptr;
static GDExtensionVariantFromTypeConstructorFunc g_from_float = nullptr;
static GDExtensionVariantFromTypeConstructorFunc g_from_vec2 = nullptr;
static GDExtensionVariantFromTypeConstructorFunc g_from_string = nullptr;

static GDExtensionTypeFromVariantConstructorFunc g_to_bool = nullptr;
static GDExtensionTypeFromVariantConstructorFunc g_to_int = nullptr;

static GDExtensionPtrDestructor g_destroy_string_name = nullptr;
static GDExtensionPtrDestructor g_destroy_string = nullptr;

static OpaqueStringName g_class_name = {};
static OpaqueStringName g_parent_name = {};

struct GCMouseLockInstance {
	GDExtensionObjectPtr owner;
};

static GDExtensionObjectPtr ext_create_instance(void * /*p_userdata*/, GDExtensionBool /*p_notify_postinitialize*/) {
	GDExtensionObjectPtr obj = g_construct_object2(&g_parent_name);
	GCMouseLockInstance *inst = static_cast<GCMouseLockInstance *>(g_mem_alloc(sizeof(GCMouseLockInstance)));
	inst->owner = obj;
	g_object_set_instance(obj, &g_class_name, inst);
	return obj;
}

static void ext_free_instance(void * /*p_userdata*/, GDExtensionClassInstancePtr p_instance) {
	if (p_instance) {
		g_mem_free(p_instance);
	}
}

// --- Native implementations ---

static void impl_set_pointer_locked(GDExtensionBool locked) {
	[[IPadOSMouseLockController shared] setPointerLocked:(locked != 0)];
}

static void impl_reassert_pointer_lock(void) {
	[[IPadOSMouseLockController shared] reassertPointerLock];
}

static GDExtensionBool impl_is_pointer_locked(void) {
	os_unfair_lock_lock(&g_lock);
	BOOL locked = g_os_pointer_locked;
	os_unfair_lock_unlock(&g_lock);
	return locked ? 1 : 0;
}

static GDExtensionBool impl_is_pointer_lock_requested(void) {
	os_unfair_lock_lock(&g_lock);
	BOOL requested = g_pointer_lock_requested;
	os_unfair_lock_unlock(&g_lock);
	return requested ? 1 : 0;
}

static GDExtensionBool impl_is_mouse_connected(void) {
	os_unfair_lock_lock(&g_lock);
	BOOL connected = g_mouse_connected;
	os_unfair_lock_unlock(&g_lock);
	return connected ? 1 : 0;
}

static GDExtensionBool impl_is_window_fullscreen(void) {
	os_unfair_lock_lock(&g_lock);
	BOOL full = g_window_fullscreen;
	os_unfair_lock_unlock(&g_lock);
	return full ? 1 : 0;
}

static GodotVector2 impl_consume_delta(void) {
	os_unfair_lock_lock(&g_lock);
	GodotVector2 v = { g_delta_x, g_delta_y };
	g_delta_x = 0.0f;
	g_delta_y = 0.0f;
	os_unfair_lock_unlock(&g_lock);
	return v;
}

static GDExtensionInt impl_get_button_mask(void) {
	os_unfair_lock_lock(&g_lock);
	int64_t mask = g_button_mask;
	os_unfair_lock_unlock(&g_lock);
	return mask;
}

static double impl_consume_scroll_y(void) {
	os_unfair_lock_lock(&g_lock);
	double val = (double)g_scroll_y;
	g_scroll_y = 0.0f;
	os_unfair_lock_unlock(&g_lock);
	return val;
}

static void impl_set_preferred_fps(GDExtensionInt fps) {
	[[IPadOSMouseLockController shared] setPreferredFPS:(int)fps];
}

static void fill_diagnostics_string(OpaqueString *out_str) {
	os_unfair_lock_lock(&g_lock);
	BOOL osLock = g_os_pointer_locked;
	BOOL req = g_pointer_lock_requested;
	int mice = g_mouse_count;
	BOOL full = g_window_fullscreen;
	int sc = g_scene_state;
	uint64_t polls = g_prefers_query_count;
	uint64_t gcm = g_gcmouse_event_count;
	uint64_t clks = g_user_click_reasserts;
	os_unfair_lock_unlock(&g_lock);

	const char *scLabel = (sc == 0) ? "FG" : ((sc == 1) ? "INACT" : ((sc == 2) ? "BG" : "NONE"));
	char buf[224];
	snprintf(
			buf,
			sizeof(buf),
			"OS=%s Req=%s Mice=%d Full=%s Scene=%s Q=%llu Ev=%llu C=%llu",
			osLock ? "YES" : "NO",
			req ? "YES" : "NO",
			mice,
			full ? "YES" : "NO",
			scLabel,
			(unsigned long long)polls,
			(unsigned long long)gcm,
			(unsigned long long)clks);
	g_string_new(out_str, buf);
}

static void call_get_lock_diagnostics(void *, GDExtensionClassInstancePtr, const GDExtensionConstVariantPtr *, GDExtensionInt, GDExtensionVariantPtr r_ret, GDExtensionCallError *r_err) {
	OpaqueString s = {};
	fill_diagnostics_string(&s);
	g_from_string(r_ret, &s);
	g_destroy_string(&s);
	r_err->error = GDEXTENSION_CALL_OK;
}

static void ptrcall_get_lock_diagnostics(void *, GDExtensionClassInstancePtr, const GDExtensionConstTypePtr *, GDExtensionTypePtr r_ret) {
	if (r_ret) {
		g_destroy_string(r_ret);
		memset(r_ret, 0, sizeof(OpaqueString));
		fill_diagnostics_string(static_cast<OpaqueString *>(r_ret));
	}
}

// --- Method trampolines (call + ptrcall) ---

#define DEFINE_VOID_ARG0(NAME, IMPL) \
	static void call_##NAME(void *, GDExtensionClassInstancePtr, const GDExtensionConstVariantPtr *, GDExtensionInt, GDExtensionVariantPtr, GDExtensionCallError *r_err) { \
		IMPL(); \
		r_err->error = GDEXTENSION_CALL_OK; \
	} \
	static void ptrcall_##NAME(void *, GDExtensionClassInstancePtr, const GDExtensionConstTypePtr *, GDExtensionTypePtr) { \
		IMPL(); \
	}

#define DEFINE_VOID_ARG1_BOOL(NAME, IMPL) \
	static void call_##NAME(void *, GDExtensionClassInstancePtr, const GDExtensionConstVariantPtr *p_args, GDExtensionInt p_arg_count, GDExtensionVariantPtr, GDExtensionCallError *r_err) { \
		if (p_arg_count < 1) { r_err->error = GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS; r_err->expected = 1; return; } \
		GDExtensionBool arg0 = 0; \
		g_to_bool(&arg0, const_cast<GDExtensionVariantPtr>(p_args[0])); \
		IMPL(arg0); \
		r_err->error = GDEXTENSION_CALL_OK; \
	} \
	static void ptrcall_##NAME(void *, GDExtensionClassInstancePtr, const GDExtensionConstTypePtr *p_args, GDExtensionTypePtr) { \
		IMPL(*static_cast<const GDExtensionBool *>(p_args[0])); \
	}

#define DEFINE_VOID_ARG1_INT(NAME, IMPL) \
	static void call_##NAME(void *, GDExtensionClassInstancePtr, const GDExtensionConstVariantPtr *p_args, GDExtensionInt p_arg_count, GDExtensionVariantPtr, GDExtensionCallError *r_err) { \
		if (p_arg_count < 1) { r_err->error = GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS; r_err->expected = 1; return; } \
		GDExtensionInt arg0 = 0; \
		g_to_int(&arg0, const_cast<GDExtensionVariantPtr>(p_args[0])); \
		IMPL(arg0); \
		r_err->error = GDEXTENSION_CALL_OK; \
	} \
	static void ptrcall_##NAME(void *, GDExtensionClassInstancePtr, const GDExtensionConstTypePtr *p_args, GDExtensionTypePtr) { \
		IMPL(*static_cast<const GDExtensionInt *>(p_args[0])); \
	}

#define DEFINE_RET0(NAME, RET_TYPE, FROM_FN, IMPL) \
	static void call_##NAME(void *, GDExtensionClassInstancePtr, const GDExtensionConstVariantPtr *, GDExtensionInt, GDExtensionVariantPtr r_ret, GDExtensionCallError *r_err) { \
		RET_TYPE res = IMPL(); \
		FROM_FN(r_ret, &res); \
		r_err->error = GDEXTENSION_CALL_OK; \
	} \
	static void ptrcall_##NAME(void *, GDExtensionClassInstancePtr, const GDExtensionConstTypePtr *, GDExtensionTypePtr r_ret) { \
		*static_cast<RET_TYPE *>(r_ret) = IMPL(); \
	}

DEFINE_VOID_ARG1_BOOL(set_pointer_locked, impl_set_pointer_locked)
DEFINE_VOID_ARG0(reassert_pointer_lock, impl_reassert_pointer_lock)
DEFINE_RET0(is_pointer_locked, GDExtensionBool, g_from_bool, impl_is_pointer_locked)
DEFINE_RET0(is_pointer_lock_requested, GDExtensionBool, g_from_bool, impl_is_pointer_lock_requested)
DEFINE_RET0(is_mouse_connected, GDExtensionBool, g_from_bool, impl_is_mouse_connected)
DEFINE_RET0(is_window_fullscreen, GDExtensionBool, g_from_bool, impl_is_window_fullscreen)
DEFINE_RET0(consume_delta, GodotVector2, g_from_vec2, impl_consume_delta)
DEFINE_RET0(get_button_mask, GDExtensionInt, g_from_int, impl_get_button_mask)
DEFINE_RET0(consume_scroll_y, double, g_from_float, impl_consume_scroll_y)
DEFINE_VOID_ARG1_INT(set_preferred_fps, impl_set_preferred_fps)

static void register_method_void_arg0(const char *method_name, GDExtensionClassMethodCall call_fn, GDExtensionClassMethodPtrCall ptrcall_fn) {
	OpaqueStringName m_name = {};
	g_string_name_new(&m_name, method_name);

	GDExtensionClassMethodInfo info = {};
	info.name = &m_name;
	info.call_func = call_fn;
	info.ptrcall_func = ptrcall_fn;
	info.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT;
	info.has_return_value = 0;
	info.argument_count = 0;

	g_register_method(g_library, &g_class_name, &info);

	g_destroy_string_name(&m_name);
}

static void register_method_void_arg1(const char *method_name, GDExtensionVariantType arg_type, const char *arg_name, GDExtensionClassMethodCall call_fn, GDExtensionClassMethodPtrCall ptrcall_fn) {
	OpaqueStringName m_name = {};
	OpaqueStringName a_name = {};
	OpaqueStringName empty_sn = {};
	OpaqueString empty_str = {};
	g_string_name_new(&m_name, method_name);
	g_string_name_new(&a_name, arg_name);
	g_string_name_new(&empty_sn, "");
	g_string_new(&empty_str, "");

	GDExtensionPropertyInfo arg_info = {};
	arg_info.type = arg_type;
	arg_info.name = &a_name;
	arg_info.class_name = &empty_sn;
	arg_info.hint = 0;
	arg_info.hint_string = &empty_str;
	arg_info.usage = 6; // PROPERTY_USAGE_DEFAULT

	GDExtensionClassMethodArgumentMetadata arg_meta = GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;

	GDExtensionClassMethodInfo info = {};
	info.name = &m_name;
	info.call_func = call_fn;
	info.ptrcall_func = ptrcall_fn;
	info.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT;
	info.has_return_value = 0;
	info.argument_count = 1;
	info.arguments_info = &arg_info;
	info.arguments_metadata = &arg_meta;

	g_register_method(g_library, &g_class_name, &info);

	g_destroy_string_name(&m_name);
	g_destroy_string_name(&a_name);
	g_destroy_string_name(&empty_sn);
	g_destroy_string(&empty_str);
}

static void register_method_ret0(const char *method_name, GDExtensionVariantType ret_type, GDExtensionClassMethodCall call_fn, GDExtensionClassMethodPtrCall ptrcall_fn) {
	OpaqueStringName m_name = {};
	OpaqueStringName empty_sn = {};
	OpaqueString empty_str = {};
	g_string_name_new(&m_name, method_name);
	g_string_name_new(&empty_sn, "");
	g_string_new(&empty_str, "");

	GDExtensionPropertyInfo ret_info = {};
	ret_info.type = ret_type;
	ret_info.name = &empty_sn;
	ret_info.class_name = &empty_sn;
	ret_info.hint = 0;
	ret_info.hint_string = &empty_str;
	ret_info.usage = 6; // PROPERTY_USAGE_DEFAULT

	GDExtensionClassMethodInfo info = {};
	info.name = &m_name;
	info.call_func = call_fn;
	info.ptrcall_func = ptrcall_fn;
	info.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT;
	info.has_return_value = 1;
	info.return_value_info = &ret_info;
	info.return_value_metadata = GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;

	g_register_method(g_library, &g_class_name, &info);

	g_destroy_string_name(&m_name);
	g_destroy_string_name(&empty_sn);
	g_destroy_string(&empty_str);
}

static void ext_initialize_level(void * /*p_userdata*/, GDExtensionInitializationLevel p_level) {
	if (p_level != GDEXTENSION_INITIALIZATION_SCENE) {
		return;
	}

	g_string_name_new(&g_class_name, "GCMouseLock");
	g_string_name_new(&g_parent_name, "Object");

	GDExtensionClassCreationInfo4 ci = {};
	ci.is_virtual = 0;
	ci.is_abstract = 0;
	ci.is_exposed = 1;
	ci.is_runtime = 0;
	ci.create_instance_func = ext_create_instance;
	ci.free_instance_func = ext_free_instance;

	g_register_class4(g_library, &g_class_name, &g_parent_name, &ci);

	register_method_void_arg1("set_pointer_locked", GDEXTENSION_VARIANT_TYPE_BOOL, "locked", call_set_pointer_locked, ptrcall_set_pointer_locked);
	register_method_void_arg0("reassert_pointer_lock", call_reassert_pointer_lock, ptrcall_reassert_pointer_lock);
	register_method_ret0("is_pointer_locked", GDEXTENSION_VARIANT_TYPE_BOOL, call_is_pointer_locked, ptrcall_is_pointer_locked);
	register_method_ret0("is_pointer_lock_requested", GDEXTENSION_VARIANT_TYPE_BOOL, call_is_pointer_lock_requested, ptrcall_is_pointer_lock_requested);
	register_method_ret0("is_mouse_connected", GDEXTENSION_VARIANT_TYPE_BOOL, call_is_mouse_connected, ptrcall_is_mouse_connected);
	register_method_ret0("is_window_fullscreen", GDEXTENSION_VARIANT_TYPE_BOOL, call_is_window_fullscreen, ptrcall_is_window_fullscreen);
	register_method_ret0("get_lock_diagnostics", GDEXTENSION_VARIANT_TYPE_STRING, call_get_lock_diagnostics, ptrcall_get_lock_diagnostics);
	register_method_ret0("consume_delta", GDEXTENSION_VARIANT_TYPE_VECTOR2, call_consume_delta, ptrcall_consume_delta);
	register_method_ret0("get_button_mask", GDEXTENSION_VARIANT_TYPE_INT, call_get_button_mask, ptrcall_get_button_mask);
	register_method_ret0("consume_scroll_y", GDEXTENSION_VARIANT_TYPE_FLOAT, call_consume_scroll_y, ptrcall_consume_scroll_y);
	register_method_void_arg1("set_preferred_fps", GDEXTENSION_VARIANT_TYPE_INT, "fps", call_set_preferred_fps, ptrcall_set_preferred_fps);

	// Ensure GCMouse / UIPointerLockState observers are active even if .gdip init runs later.
	[[IPadOSMouseLockController shared] start];
}

static void ext_deinitialize_level(void * /*p_userdata*/, GDExtensionInitializationLevel p_level) {
	if (p_level != GDEXTENSION_INITIALIZATION_SCENE) {
		return;
	}
	if (g_destroy_string_name) {
		g_destroy_string_name(&g_class_name);
		g_destroy_string_name(&g_parent_name);
	}
}

} // namespace

extern "C" __attribute__((visibility("default"))) GDExtensionBool gdextension_ipados_mouse_lock_init(
		GDExtensionInterfaceGetProcAddress p_get_proc_address,
		GDExtensionClassLibraryPtr p_library,
		GDExtensionInitialization *r_initialization) {
	if (!p_get_proc_address || !r_initialization) {
		return 0;
	}
	g_library = p_library;

	g_string_name_new = reinterpret_cast<GDExtensionInterfaceStringNameNewWithUtf8Chars>(p_get_proc_address("string_name_new_with_utf8_chars"));
	g_string_new = reinterpret_cast<GDExtensionInterfaceStringNewWithUtf8Chars>(p_get_proc_address("string_new_with_utf8_chars"));
	g_get_from_variant = reinterpret_cast<GDExtensionInterfaceGetVariantFromTypeConstructor>(p_get_proc_address("get_variant_from_type_constructor"));
	g_get_to_variant = reinterpret_cast<GDExtensionInterfaceGetVariantToTypeConstructor>(p_get_proc_address("get_variant_to_type_constructor"));
	g_get_ptr_destructor = reinterpret_cast<GDExtensionInterfaceVariantGetPtrDestructor>(p_get_proc_address("variant_get_ptr_destructor"));
	g_construct_object2 = reinterpret_cast<GDExtensionInterfaceClassdbConstructObject2>(p_get_proc_address("classdb_construct_object2"));
	g_object_set_instance = reinterpret_cast<GDExtensionInterfaceObjectSetInstance>(p_get_proc_address("object_set_instance"));
	g_register_class4 = reinterpret_cast<GDExtensionInterfaceClassdbRegisterExtensionClass4>(p_get_proc_address("classdb_register_extension_class4"));
	g_register_method = reinterpret_cast<GDExtensionInterfaceClassdbRegisterExtensionClassMethod>(p_get_proc_address("classdb_register_extension_class_method"));
	g_mem_alloc = reinterpret_cast<GDExtensionInterfaceMemAlloc>(p_get_proc_address("mem_alloc"));
	g_mem_free = reinterpret_cast<GDExtensionInterfaceMemFree>(p_get_proc_address("mem_free"));

	if (!g_string_name_new || !g_string_new || !g_get_from_variant || !g_get_to_variant ||
			!g_get_ptr_destructor || !g_construct_object2 || !g_object_set_instance ||
			!g_register_class4 || !g_register_method || !g_mem_alloc || !g_mem_free) {
		return 0;
	}

	g_from_bool = g_get_from_variant(GDEXTENSION_VARIANT_TYPE_BOOL);
	g_from_int = g_get_from_variant(GDEXTENSION_VARIANT_TYPE_INT);
	g_from_float = g_get_from_variant(GDEXTENSION_VARIANT_TYPE_FLOAT);
	g_from_vec2 = g_get_from_variant(GDEXTENSION_VARIANT_TYPE_VECTOR2);
	g_from_string = g_get_from_variant(GDEXTENSION_VARIANT_TYPE_STRING);

	g_to_bool = g_get_to_variant(GDEXTENSION_VARIANT_TYPE_BOOL);
	g_to_int = g_get_to_variant(GDEXTENSION_VARIANT_TYPE_INT);

	g_destroy_string_name = g_get_ptr_destructor(GDEXTENSION_VARIANT_TYPE_STRING_NAME);
	g_destroy_string = g_get_ptr_destructor(GDEXTENSION_VARIANT_TYPE_STRING);

	r_initialization->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
	r_initialization->userdata = nullptr;
	r_initialization->initialize = ext_initialize_level;
	r_initialization->deinitialize = ext_deinitialize_level;
	return 1;
}
