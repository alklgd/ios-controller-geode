// iOS Controller Support - Geode mod for Geometry Dash on iOS
// Uses Apple's GameController framework (GCController) and polls controller
// state once per frame on the main thread, so all GD/Cocos calls happen on
// the main thread.

#include <Geode/Geode.hpp>
#include <Geode/modify/PlayLayer.hpp>
#include <Geode/modify/UILayer.hpp>
#include <Geode/modify/PauseLayer.hpp>
#include <Geode/modify/EndLevelLayer.hpp>
#include <Geode/modify/RetryLevelLayer.hpp>
#include <Geode/utils/cocos.hpp>

#import <Foundation/Foundation.h>
#import <GameController/GameController.h>

#include <array>
#include <cmath>
#include <string>
#include <string_view>

using namespace geode::prelude;

// ---------------------------------------------------------------------------
// Buttons
// ---------------------------------------------------------------------------

enum class Btn : int {
	None = 0,
	A, B, X, Y,
	L1, R1, L2, R2,
	DUp, DDown, DLeft, DRight,
	L3, R3,
	Menu, Options,
	Count
};

static constexpr size_t BTN_COUNT = static_cast<size_t>(Btn::Count);

static Btn btnFromName(std::string_view name) {
	if (name == "A / Cross") return Btn::A;
	if (name == "B / Circle") return Btn::B;
	if (name == "X / Square") return Btn::X;
	if (name == "Y / Triangle") return Btn::Y;
	if (name == "L1 / LB") return Btn::L1;
	if (name == "R1 / RB") return Btn::R1;
	if (name == "L2 / LT") return Btn::L2;
	if (name == "R2 / RT") return Btn::R2;
	if (name == "D-Pad Up") return Btn::DUp;
	if (name == "D-Pad Down") return Btn::DDown;
	if (name == "D-Pad Left") return Btn::DLeft;
	if (name == "D-Pad Right") return Btn::DRight;
	if (name == "L3 (Left Stick Click)") return Btn::L3;
	if (name == "R3 (Right Stick Click)") return Btn::R3;
	if (name == "Menu / Start") return Btn::Menu;
	if (name == "Options / Select") return Btn::Options;
	return Btn::None;
}

// Actions that can be bound
enum Act : int {
	P1Jump = 0, P2Jump,
	P1Left, P1Right,
	P2Left, P2Right,
	PlaceCP, RemoveCP,
	Pause, Restart,
	ACT_COUNT
};

// Gameplay "virtual buttons" sent through GJBaseGameLayer::handleButton
enum VB : int { VP1Jump = 0, VP2Jump, VP1Left, VP1Right, VP2Left, VP2Right, VB_COUNT };

struct Config {
	bool enabled = true;
	bool overrideGeode = true;
	bool toast = true;
	bool leftStick = true;
	bool rightStick = true;
	float deadzone = 0.35f;
	bool swapPlayers = false;
	bool practiceButtons = true;
	bool pauseButtons = true;
	// [action][0] primary, [action][1] secondary
	std::array<std::array<Btn, 2>, ACT_COUNT> binds{};
};

static Config g_cfg;
static bool g_releaseRequested = false; // set when binds/settings change

static Btn settingBtn(const char* key) {
	return btnFromName(Mod::get()->getSettingValue<std::string>(key));
}

static void loadConfig() {
	auto mod = Mod::get();
	g_cfg.enabled = mod->getSettingValue<bool>("enable-controller");
	g_cfg.overrideGeode = mod->getSettingValue<bool>("override-geode-input");
	g_cfg.toast = mod->getSettingValue<bool>("show-connect-toast");
	g_cfg.leftStick = mod->getSettingValue<bool>("left-stick-platformer");
	g_cfg.rightStick = mod->getSettingValue<bool>("right-stick-platformer");
	g_cfg.deadzone = static_cast<float>(mod->getSettingValue<double>("stick-deadzone"));
	if (g_cfg.deadzone < 0.01f) g_cfg.deadzone = 0.01f;
	if (g_cfg.deadzone > 0.99f) g_cfg.deadzone = 0.99f;
	g_cfg.swapPlayers = mod->getSettingValue<bool>("swap-p1-p2");
	g_cfg.practiceButtons = mod->getSettingValue<bool>("enable-practice-buttons");
	g_cfg.pauseButtons = mod->getSettingValue<bool>("enable-pause-button");

	for (auto& b : g_cfg.binds) { b[0] = Btn::None; b[1] = Btn::None; }
	g_cfg.binds[P1Jump][0] = settingBtn("bind-p1-jump");
	g_cfg.binds[P1Jump][1] = settingBtn("bind-p1-jump-2");
	g_cfg.binds[P2Jump][0] = settingBtn("bind-p2-jump");
	g_cfg.binds[P2Jump][1] = settingBtn("bind-p2-jump-2");
	g_cfg.binds[P1Left][0] = settingBtn("bind-p1-left");
	g_cfg.binds[P1Right][0] = settingBtn("bind-p1-right");
	g_cfg.binds[P2Left][0] = settingBtn("bind-p2-left");
	g_cfg.binds[P2Right][0] = settingBtn("bind-p2-right");
	g_cfg.binds[PlaceCP][0] = settingBtn("bind-place-checkpoint");
	g_cfg.binds[RemoveCP][0] = settingBtn("bind-remove-checkpoint");
	g_cfg.binds[Pause][0] = settingBtn("bind-pause");
	g_cfg.binds[Restart][0] = settingBtn("bind-restart");
}

// ---------------------------------------------------------------------------
// Controller state (main thread only)
// ---------------------------------------------------------------------------

struct PadState {
	std::array<bool, BTN_COUNT> btn{};
	float lx = 0.f;
	float rx = 0.f;
	int controllers = 0;

	void mergeButton(Btn b, bool pressed) {
		if (pressed) btn[static_cast<size_t>(b)] = true;
	}
};

static bool isDown(PadState const& s, Btn b) {
	return b != Btn::None && s.btn[static_cast<size_t>(b)];
}

// An action is active if ANY of its binds is held (primary OR secondary),
// so releasing one of two jump binds while the other is held keeps jumping.
static bool actionActive(PadState const& s, int act) {
	return isDown(s, g_cfg.binds[act][0]) || isDown(s, g_cfg.binds[act][1]);
}

static PadState pollControllers() {
	PadState s;
	@autoreleasepool {
		NSArray<GCController*>* controllers = [GCController controllers];
		for (GCController* c in controllers) {
			GCExtendedGamepad* pad = c.extendedGamepad;
			if (pad) {
				s.controllers++;
				s.mergeButton(Btn::A, pad.buttonA.isPressed);
				s.mergeButton(Btn::B, pad.buttonB.isPressed);
				s.mergeButton(Btn::X, pad.buttonX.isPressed);
				s.mergeButton(Btn::Y, pad.buttonY.isPressed);
				s.mergeButton(Btn::L1, pad.leftShoulder.isPressed);
				s.mergeButton(Btn::R1, pad.rightShoulder.isPressed);
				s.mergeButton(Btn::L2, pad.leftTrigger.isPressed);
				s.mergeButton(Btn::R2, pad.rightTrigger.isPressed);
				s.mergeButton(Btn::DUp, pad.dpad.up.isPressed);
				s.mergeButton(Btn::DDown, pad.dpad.down.isPressed);
				s.mergeButton(Btn::DLeft, pad.dpad.left.isPressed);
				s.mergeButton(Btn::DRight, pad.dpad.right.isPressed);
				if (pad.leftThumbstickButton) s.mergeButton(Btn::L3, pad.leftThumbstickButton.isPressed);
				if (pad.rightThumbstickButton) s.mergeButton(Btn::R3, pad.rightThumbstickButton.isPressed);
				if (pad.buttonMenu) s.mergeButton(Btn::Menu, pad.buttonMenu.isPressed);
				if (pad.buttonOptions) s.mergeButton(Btn::Options, pad.buttonOptions.isPressed);

				float lx = pad.leftThumbstick.xAxis.value;
				float rx = pad.rightThumbstick.xAxis.value;
				if (std::fabs(lx) > std::fabs(s.lx)) s.lx = lx;
				if (std::fabs(rx) > std::fabs(s.rx)) s.rx = rx;
				continue;
			}
			// Fallback for simple controllers (micro gamepad profile, e.g. Siri Remote style)
			GCMicroGamepad* micro = c.microGamepad;
			if (micro) {
				s.controllers++;
				s.mergeButton(Btn::A, micro.buttonA.isPressed);
				s.mergeButton(Btn::X, micro.buttonX.isPressed);
				s.mergeButton(Btn::DUp, micro.dpad.up.isPressed);
				s.mergeButton(Btn::DDown, micro.dpad.down.isPressed);
				s.mergeButton(Btn::DLeft, micro.dpad.left.isPressed);
				s.mergeButton(Btn::DRight, micro.dpad.right.isPressed);
				if (micro.buttonMenu) s.mergeButton(Btn::Menu, micro.buttonMenu.isPressed);
				float lx = micro.dpad.xAxis.value;
				if (std::fabs(lx) > std::fabs(s.lx)) s.lx = lx;
			}
		}
	}
	return s;
}

// ---------------------------------------------------------------------------
// Sharing controller input with Geode / other mods (e.g. Eclipse Mod Menu)
// ---------------------------------------------------------------------------
// Geode 6 (loader/src/platform/ios/input.mm) installs extendedGamepad.valueChangedHandler
// when a controller connects and forwards every button as a CONTROLLER_* key code:
// first to geode::KeyboardInputEvent listeners, then to CCKeyboardDispatcher.
// Other mods rely on those events: Eclipse Mod Menu (1.10.x) listens to
// KeyboardInputEvent and maps CONTROLLER_A .. CONTROLLER_Right to its gamepad keys,
// both for recording keybinds and for triggering them.
//
// v1.0.0 replaced that handler with an empty block, which stopped Geode from
// emitting CONTROLLER_* events at all, so Eclipse never saw controller presses.
// Instead we now leave Geode's handler alone and only stop Geometry Dash's own
// gameplay layers from acting on CONTROLLER_* keys while this mod's binds are
// active (see the hooks at the bottom). The events still reach Geode's event
// listeners and every other mod.

static bool isControllerKey(cocos2d::enumKeyCodes key) {
	int k = static_cast<int>(key);
	// CONTROLLER_A (0x3E9) .. CONTROLLER2_RTHUMBSTICK_RIGHT (0x414)
	if (k >= static_cast<int>(cocos2d::enumKeyCodes::CONTROLLER_A) &&
	    k <= static_cast<int>(cocos2d::enumKeyCodes::CONTROLLER2_RTHUMBSTICK_RIGHT)) return true;
	// CONTROLLER_L3 / CONTROLLER_R3 (0x1201 .. 0x1204)
	if (k >= static_cast<int>(cocos2d::enumKeyCodes::CONTROLLER_L3) &&
	    k <= static_cast<int>(cocos2d::enumKeyCodes::CONTROLLER2_R3)) return true;
	return false;
}

// True when this mod drives gameplay itself, so GD's own controller key handling
// inside a level must be ignored to avoid doubled inputs.
static bool suppressGDControllerKeys(cocos2d::enumKeyCodes key) {
	return g_cfg.enabled && g_cfg.overrideGeode && isControllerKey(key);
}

// ---------------------------------------------------------------------------
// Game interaction
// ---------------------------------------------------------------------------

struct HeldState {
	PlayLayer* layer = nullptr; // layer the held buttons were sent to
	std::array<bool, VB_COUNT> held{};
	std::array<bool, ACT_COUNT> prevAction{};
	int lastControllerCount = -1;
};

static HeldState g_state;

static void sendVB(PlayLayer* pl, int vb, bool down) {
	int button = static_cast<int>(PlayerButton::Jump);
	bool player1 = true;
	switch (vb) {
		case VP1Jump: button = static_cast<int>(PlayerButton::Jump); player1 = true; break;
		case VP2Jump: button = static_cast<int>(PlayerButton::Jump); player1 = false; break;
		case VP1Left: button = static_cast<int>(PlayerButton::Left); player1 = true; break;
		case VP1Right: button = static_cast<int>(PlayerButton::Right); player1 = true; break;
		case VP2Left: button = static_cast<int>(PlayerButton::Left); player1 = false; break;
		case VP2Right: button = static_cast<int>(PlayerButton::Right); player1 = false; break;
		default: return;
	}
	pl->handleButton(down, button, player1);
}

// Release everything we are holding on the given layer (if it is still the active one)
static void releaseAll(PlayLayer* current) {
	if (g_state.layer && g_state.layer == current) {
		for (int i = 0; i < VB_COUNT; i++) {
			if (g_state.held[i]) sendVB(current, i, false);
		}
	}
	g_state.held.fill(false);
	g_state.layer = current;
}

static PauseLayer* findPauseRecursive(CCNode* node, int depth) {
	if (!node || depth > 6) return nullptr;
	if (auto p = typeinfo_cast<PauseLayer*>(node)) return p;
	auto children = node->getChildren();
	if (!children) return nullptr;
	for (unsigned int i = 0; i < children->count(); i++) {
		auto child = static_cast<CCNode*>(children->objectAtIndex(i));
		if (auto p = findPauseRecursive(child, depth + 1)) return p;
	}
	return nullptr;
}

static PauseLayer* findPauseLayer() {
	return findPauseRecursive(CCDirector::get()->getRunningScene(), 0);
}

static void doPauseToggle() {
	auto pl = PlayLayer::get();
	if (!pl) return;
	if (pl->m_isPaused) {
		if (auto pause = findPauseLayer()) pause->onResume(nullptr);
	}
	else if (!pl->m_hasCompletedLevel) {
		releaseAll(pl);
		pl->pauseGame(false);
	}
}

static void doRestart() {
	auto pl = PlayLayer::get();
	if (!pl) return;
	releaseAll(pl);
	if (pl->m_isPaused) {
		if (auto pause = findPauseLayer()) {
			pause->onRestart(nullptr);
			return;
		}
	}
	pl->resetLevel();
}

static void tick() {
	PlayLayer* pl = PlayLayer::get();

	// Level changed or left: forget held buttons (old layer is gone / reset)
	if (pl != g_state.layer) {
		g_state.held.fill(false);
		g_state.layer = pl;
	}

	PadState pad = pollControllers();

	bool disconnected = g_state.lastControllerCount > 0 && pad.controllers < g_state.lastControllerCount;
	g_state.lastControllerCount = pad.controllers;

	if (g_releaseRequested || disconnected) {
		if (pl) releaseAll(pl);
		else g_state.held.fill(false);
		g_releaseRequested = false;
	}

	// If the user chose to keep Geode's built-in handling, this mod stays out of the way.
	if (!g_cfg.enabled || !g_cfg.overrideGeode) {
		if (pl) releaseAll(pl);
		g_state.prevAction.fill(false);
		return;
	}

	if (!pl) {
		g_state.prevAction.fill(false);
		return;
	}

	bool twoPlayer = pl->m_levelSettings && pl->m_levelSettings->m_twoPlayerMode;
	bool platformer = pl->m_isPlatformer;
	bool paused = pl->m_isPaused;
	bool dead = pl->m_playerDied || pl->m_hasCompletedLevel;

	// Which physical action group drives which player
	bool swap = twoPlayer && g_cfg.swapPlayers;
	int p1JumpAct = swap ? P2Jump : P1Jump;
	int p2JumpAct = swap ? P1Jump : P2Jump;
	int p1LeftAct = swap ? P2Left : P1Left;
	int p1RightAct = swap ? P2Right : P1Right;
	int p2LeftAct = swap ? P1Left : P2Left;
	int p2RightAct = swap ? P1Right : P2Right;
	// sticks follow the swap too
	float p1StickX = swap ? pad.rx : pad.lx;
	float p2StickX = swap ? pad.lx : pad.rx;
	bool p1StickOn = swap ? g_cfg.rightStick : g_cfg.leftStick;
	bool p2StickOn = swap ? g_cfg.leftStick : g_cfg.rightStick;

	std::array<bool, VB_COUNT> want{};
	if (!paused && !dead) {
		want[VP1Jump] = actionActive(pad, p1JumpAct);
		if (twoPlayer) want[VP2Jump] = actionActive(pad, p2JumpAct);
		if (platformer) {
			want[VP1Left] = actionActive(pad, p1LeftAct) || (p1StickOn && p1StickX < -g_cfg.deadzone);
			want[VP1Right] = actionActive(pad, p1RightAct) || (p1StickOn && p1StickX > g_cfg.deadzone);
			if (twoPlayer) {
				want[VP2Left] = actionActive(pad, p2LeftAct) || (p2StickOn && p2StickX < -g_cfg.deadzone);
				want[VP2Right] = actionActive(pad, p2RightAct) || (p2StickOn && p2StickX > g_cfg.deadzone);
			}
			// don't hold both directions at once
			if (want[VP1Left] && want[VP1Right]) { want[VP1Left] = false; want[VP1Right] = false; }
			if (want[VP2Left] && want[VP2Right]) { want[VP2Left] = false; want[VP2Right] = false; }
		}
	}

	// Edge-triggered: only call handleButton on transitions
	for (int i = 0; i < VB_COUNT; i++) {
		if (want[i] != g_state.held[i]) {
			sendVB(pl, i, want[i]);
			g_state.held[i] = want[i];
		}
	}
	g_state.layer = pl;

	// One-shot actions (fire on press edge)
	std::array<bool, ACT_COUNT> now{};
	for (int a = 0; a < ACT_COUNT; a++) now[a] = actionActive(pad, a);

	auto pressedEdge = [&](int a) { return now[a] && !g_state.prevAction[a]; };

	if (g_cfg.practiceButtons && pl->m_isPracticeMode && !paused && !dead) {
		if (pressedEdge(PlaceCP)) {
			pl->markCheckpoint();
		}
		if (pressedEdge(RemoveCP)) {
			if (pl->m_checkpointArray && pl->m_checkpointArray->count() > 0) {
				pl->removeCheckpoint(false);
			}
		}
	}

	if (g_cfg.pauseButtons) {
		if (pressedEdge(Pause)) {
			doPauseToggle();
		}
		if (pressedEdge(Restart)) {
			doRestart();
		}
	}

	g_state.prevAction = now;
}

// ---------------------------------------------------------------------------
// Per-frame ticker + notifications
// ---------------------------------------------------------------------------

class ControllerTicker : public CCObject {
public:
	void onTick(float) { tick(); }
};

static void showToast(std::string const& text, NotificationIcon icon) {
	if (!g_cfg.toast) return;
	geode::queueInMainThread([text, icon] {
		if (auto n = Notification::create(text, icon, 1.5f)) n->show();
	});
}

static std::string controllerName(GCController* c) {
	if (!c) return "Controller";
	NSString* name = c.vendorName;
	if (!name || name.length == 0) return "Controller";
	return std::string([name UTF8String]);
}

static void onAnySettingChanged() {
	loadConfig();
	g_releaseRequested = true; // release anything held under the old binds
}

$on_mod(Loaded) {
	loadConfig();

	static constexpr std::array<const char*, 8> boolKeys = {
		"enable-controller", "override-geode-input", "show-connect-toast",
		"left-stick-platformer", "right-stick-platformer", "swap-p1-p2",
		"enable-practice-buttons", "enable-pause-button"
	};
	for (auto key : boolKeys) {
		listenForSettingChanges<bool>(key, [](bool) { onAnySettingChanged(); });
	}
	listenForSettingChanges<double>("stick-deadzone", [](double) { onAnySettingChanged(); });
	static constexpr std::array<const char*, 12> bindKeys = {
		"bind-p1-jump", "bind-p1-jump-2", "bind-p2-jump", "bind-p2-jump-2",
		"bind-p1-left", "bind-p1-right", "bind-p2-left", "bind-p2-right",
		"bind-place-checkpoint", "bind-remove-checkpoint", "bind-pause", "bind-restart"
	};
	for (auto key : bindKeys) {
		listenForSettingChanges<std::string>(key, [](std::string) { onAnySettingChanged(); });
	}

	auto ticker = new ControllerTicker();
	ticker->retain();
	CCDirector::sharedDirector()->getScheduler()->scheduleSelector(
		schedule_selector(ControllerTicker::onTick), ticker, 0.f, false
	);

	dispatch_async(dispatch_get_main_queue(), ^{
		NSNotificationCenter* nc = [NSNotificationCenter defaultCenter];
		[nc addObserverForName:GCControllerDidConnectNotification object:nil queue:[NSOperationQueue mainQueue]
			usingBlock:^(NSNotification* note) {
				GCController* c = (GCController*)note.object;
				showToast(controllerName(c) + " connected", NotificationIcon::Success);
			}];
		[nc addObserverForName:GCControllerDidDisconnectNotification object:nil queue:[NSOperationQueue mainQueue]
			usingBlock:^(NSNotification* note) {
				GCController* c = (GCController*)note.object;
				showToast(controllerName(c) + " disconnected", NotificationIcon::Warning);
			}];
	});
}

// Clear held state when leaving a level
class $modify(ControllerPlayLayer, PlayLayer) {
	void onExit() {
		if (g_state.layer == this) {
			g_state.held.fill(false);
			g_state.layer = nullptr;
		}
		PlayLayer::onExit();
	}
};

// ---------------------------------------------------------------------------
// Stop GD's own in-level handling of controller keys (prevents double inputs)
// ---------------------------------------------------------------------------
// CCKeyboardDispatcher delivers each key press to the top keyboard delegate as
// keyDown (UILayer::keyDown -> handleAction for the keybind actions). Swallowing
// CONTROLLER_* key presses there only affects GD's gameplay reaction; the key
// event has already been delivered to Geode's KeyboardInputEvent listeners
// (Eclipse Mod Menu etc.) before dispatch.
// Keyboard keys, and controller keys outside levels (menus), are untouched.
//
// v1.0.2: only keyDown is hooked. On iOS the keyUp implementations are tiny
// stubs (bindings c6ebc08, GeometryDash.bro):
//   UILayer::keyUp         ios 0x51898, 12 bytes before UILayer::handleAction
//   PauseLayer::keyUp      ios 0x1c136c,  8 bytes before PauseLayer::keyBackClicked
//   EndLevelLayer::keyUp   ios 0x3954e8,  8 bytes before EndLevelLayer::EndLevelLayer
//   RetryLevelLayer::keyUp ios 0x248a1c,  8 bytes before RetryLevelLayer::keyBackClicked
// An arm64 hook overwrites 4-16 bytes at the function start, so hooking these
// stubs overwrites the next function. v1.0.1 hooked EndLevelLayer::keyUp, which
// corrupted the EndLevelLayer constructor and crashed on the level-complete
// screen (JIT-Less, iOS 27.3). Those keyUp implementations are empty / do not
// drive gameplay, so they are left unhooked.

class $modify(ControllerUILayer, UILayer) {
	void keyDown(cocos2d::enumKeyCodes key, double timestamp) {
		if (suppressGDControllerKeys(key)) return;
		UILayer::keyDown(key, timestamp);
	}
};

// Pause menu: GD resumes on its Pause keybind here
class $modify(ControllerPauseLayer, PauseLayer) {
	void keyDown(cocos2d::enumKeyCodes key, double timestamp) {
		if (suppressGDControllerKeys(key)) return;
		PauseLayer::keyDown(key, timestamp);
	}
};

// End screens (level complete / retry)
class $modify(ControllerEndLevelLayer, EndLevelLayer) {
	void keyDown(cocos2d::enumKeyCodes key, double timestamp) {
		if (suppressGDControllerKeys(key)) return;
		EndLevelLayer::keyDown(key, timestamp);
	}
};

class $modify(ControllerRetryLevelLayer, RetryLevelLayer) {
	void keyDown(cocos2d::enumKeyCodes key, double timestamp) {
		if (suppressGDControllerKeys(key)) return;
		RetryLevelLayer::keyDown(key, timestamp);
	}
};
