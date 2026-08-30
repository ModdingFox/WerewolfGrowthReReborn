#include "PCH.h"

// ============================================================================
// WGR Camera Fix
//
// Problem: Skyrim's manually-controlled third-person zoom distance (the
// mouse-wheel-scrollable distance between the camera and the player) is
// clamped to a hardcoded ceiling deep in the engine. That ceiling is NOT
// exposed through any GameSetting or Papyrus/SKSE function - confirmed by
// reading SKSE64's own PapyrusCamera.cpp (Camera.UpdateThirdPerson only
// refreshes the over-the-shoulder offset for weapon-drawn state; it does
// not touch zoom distance). This is why "Werewolf Growth Reborn" style
// scale-up mods leave players unable to zoom out far enough to see their
// oversized character once grown past a certain size.
//
// Fix: RE::ThirdPersonState stores the live zoom state directly on the
// camera-state object as plain data members - targetZoomOffset /
// currentZoomOffset / posOffsetExpected / posOffsetActual - which the
// engine's own UpdateRotation() vfunc (index 0xE) recomputes every frame.
// We hook that same vfunc (the same hook point CommonLibSSE consumers like
// TrueDirectionalMovement already use in production for
// HorseCameraState/DragonCameraState), call the original implementation
// first (so all vanilla behavior is preserved as a base), and then - when
// auto-adjust is enabled - overwrite those fields with values computed
// fresh from two fixed, known-good reference constants (kVanillaZoomOffset,
// kVanillaPosOffset) and the player's *current* scale.
//
// Earlier iterations of this hook instead tried to preserve whatever value
// vanilla put in the struct (as a "baseline") and add a boost on top. That
// broke badly in practice: Skyrim persists the current zoom distance as
// part of the save, and once a save had picked up an extreme zoom value
// (e.g. from an earlier, over-aggressive tuning pass) the "baseline" being
// tracked was itself contaminated - the camera stayed "zoomed to the moon"
// forever afterwards regardless of scale or slider values, because nothing
// ever forced it back to a real, known-good number. Recomputing from fixed
// constants every frame (instead of trusting whatever is already in the
// struct) makes the fix self-correcting: any stuck/corrupted value gets
// overwritten the very next frame auto-adjust runs.
// ============================================================================

namespace {
    // Skyrim's own default third-person zoom offset - i.e. "no manual
    // scroll adjustment away from the default camera distance". Confirmed
    // via logged diagnostics on an unscaled (scale 1.0) character.
    constexpr float kVanillaZoomOffset = 0.0f;

    // Skyrim's own hardcoded over-the-shoulder framing offset. Confirmed
    // via logged diagnostics to be a constant, never adjusted by the
    // engine itself for actor size.
    const RE::NiPoint3 kVanillaPosOffset{ 30.0f, 0.0f, -10.0f };

    // How much extra zoom-out distance to add per 1.0 of scale above 1.0.
    // E.g. at scale 2.0 (double size), the camera automatically pulls back
    // by g_boostPerExtraScale units on top of kVanillaZoomOffset.
    //
    // Tuning history: 60.0 was tried first and was way too aggressive even
    // at scale 2.0 ("far out by a lot"); 8.0 was the next iteration. Both
    // this and the offset-growth knob below are read from WGRCameraFix.ini
    // (next to this DLL) at startup if present, so they can be re-tuned by
    // editing a text file and restarting the game - no rebuild required.
    // Both are also exposed live via the MCM (see Papyrus bindings below).
    float g_boostPerExtraScale = 0.5f;

    // How strongly the horizontal (X) over-the-shoulder framing offset scales
    // with actor growth. X is the side-offset that puts the camera over the
    // right shoulder. 1.0 = fully proportional; default is damped because a
    // huge shoulder offset looks strange at extreme scale.
    float g_offsetXGrowthInfluence = 0.35f;

    // How much the camera rises vertically per 1.0 of extra scale above 1.0.
    // This is an *additive* boost in world units, not a multiplier, because the
    // vanilla Z offset is -10 (slightly below center) and multiplying it by scale
    // makes it MORE negative — the camera sinks lower, the opposite of what we
    // want. Instead we add a positive upward term: at scale 11.3, with the
    // default of 100.0, the camera rises by (10.3 * 100) = 1030 units above vanilla.
    // Tune this until the crosshair sits at roughly eye/shoulder height.
    float g_offsetZHeightBoost = 100.0f;

    // Master switch for the automatic per-frame adjustment. When true
    // (default), the camera is forced to the computed-correct value every
    // frame based on current scale - manual mouse-wheel zoom will *not* be
    // respected while this is on, by design (there is no vanilla "manual
    // offset" left to preserve once we're overwriting every frame). When
    // false, this plugin's hook becomes a no-op after calling the original
    // vanilla implementation, restoring full vanilla scroll-wheel control.
    bool g_autoAdjustEnabled = true;

    // When true, scales fJumpFallHeightMin proportionally with the player's
    // scale so that fall damage thresholds feel correct for a larger actor.
    // fJumpFallHeightMin is a global GameSetting (600 Havok units by default),
    // so this affects all actors; in practice only the player is ever scaled.
    bool g_fallHeightScaleEnabled = true;

    // Vanilla value of fJumpFallHeightMin (600 Havok units). Stored so we can
    // restore it exactly when fall-height scaling is disabled or the scale
    // returns to 1.0, rather than drifting from repeated multiply/divide.
    constexpr float kVanillaFallHeightMin = 600.0f;

    // Minimal manual ini reader (avoids pulling in a config library for a
    // couple of floats/bools). Expects lines like "BoostPerExtraScale=8.0";
    // anything else is ignored. Silently does nothing if the file doesn't
    // exist, leaving the defaults above (or whatever the MCM/cosave already
    // restored) in effect. Skyrim's working directory when launched is
    // always its own install root, so this relative path resolves the same
    // way the game's own Data folder does, without needing to resolve this
    // DLL's module handle.
    void LoadSettings() {
        std::ifstream file{ "Data/SKSE/Plugins/WGRCameraFix.ini" };
        if (!file.is_open()) {
            return;
        }

        std::string line;
        while (std::getline(file, line)) {
            const auto eq = line.find('=');
            if (eq == std::string::npos) {
                continue;
            }
            std::string key = line.substr(0, eq);
            std::string value = line.substr(eq + 1);
            const auto trim = [](std::string& s) {
                while (!s.empty() && std::isspace(static_cast<unsigned char>(s.back()))) s.pop_back();
                while (!s.empty() && std::isspace(static_cast<unsigned char>(s.front()))) s.erase(s.begin());
            };
            trim(key);
            trim(value);
            if (value.empty()) {
                continue;
            }
            try {
                if (key == "BoostPerExtraScale") {
                    g_boostPerExtraScale = std::stof(value);
                } else if (key == "OffsetXGrowthInfluence") {
                    g_offsetXGrowthInfluence = std::stof(value);
                } else if (key == "OffsetZHeightBoost") {
                    g_offsetZHeightBoost = std::stof(value);
                } else if (key == "OffsetZGrowthInfluence") {
                    // Legacy key from a previous build; map to ZHeightBoost
                    // by treating it as a scale factor on the vanilla Z.
                    // This is a rough migration — users should just retune.
                    g_offsetZHeightBoost = std::stof(value) * 20.0f;
                } else if (key == "OffsetGrowthInfluence") {
                    // Older legacy key.
                    g_offsetXGrowthInfluence = std::stof(value);
                } else if (key == "AutoAdjustEnabled") {
                    g_autoAdjustEnabled = (value == "1" || value == "true" || value == "True");
                } else if (key == "FallHeightScaleEnabled") {
                    g_fallHeightScaleEnabled = (value == "1" || value == "true" || value == "True");
                }
            } catch (...) {
                // Ignore malformed lines rather than failing plugin load.
            }
        }

        REX::INFO(
            "Loaded WGRCameraFix.ini: BoostPerExtraScale={}, OffsetXGrowthInfluence={}, "
            "OffsetZHeightBoost={}, AutoAdjustEnabled={}, FallHeightScaleEnabled={}",
            g_boostPerExtraScale,
            g_offsetXGrowthInfluence,
            g_offsetZHeightBoost,
            g_autoAdjustEnabled,
            g_fallHeightScaleEnabled);
    }

    // Player's current scale, or 1.0 (i.e. "no adjustment") if the player
    // isn't in a state where scale is meaningful yet.
    float GetPlayerScale() {
        const auto* player = RE::PlayerCharacter::GetSingleton();
        if (!player || !player->Is3DLoaded()) {
            return 1.0f;
        }
        return player->GetScale();
    }

    // The camera zoom/offset values that *should* be in effect right now,
    // computed purely from the fixed vanilla constants and the given scale
    // - never from whatever happens to already be sitting in the live
    // struct. This is what makes the fix self-correcting rather than
    // able to get permanently stuck on a bad value.
    //
    // X (shoulder side-offset) and Z (vertical/crosshair height) use
    // different formulas:
    // - X scales multiplicatively (damped proportional growth)
    // - Z uses an additive upward boost per extra scale unit, because the
    //   vanilla Z is -10 (slightly below center) and multiplying it would
    //   push the camera further DOWN. Instead we add a positive term so
    //   the camera rises with the actor's eye height.
    void ComputeExpected(float a_scale, float& a_outZoom, RE::NiPoint3& a_outPos) {
        const float boost = (a_scale - 1.0f) * g_boostPerExtraScale;
        a_outZoom = kVanillaZoomOffset + boost;

        const float xScale = 1.0f + (a_scale - 1.0f) * g_offsetXGrowthInfluence;
        a_outPos.x = kVanillaPosOffset.x * xScale;
        a_outPos.y = kVanillaPosOffset.y;
        // Additive vertical lift: vanilla sits at -10, we push upward by
        // (scale-1) * heightBoost so the crosshair tracks the actor's eye height.
        a_outPos.z = kVanillaPosOffset.z + (a_scale - 1.0f) * g_offsetZHeightBoost;
    }

    // Finds the live ThirdPersonState instance, if the player is currently
    // in one (returns null in first person, mounted, dragon-riding, etc).
    // Used by the one-shot MCM reset buttons below; the per-frame hook
    // itself receives its ThirdPersonState pointer directly from the vfunc
    // call and doesn't need this.
    RE::ThirdPersonState* GetActiveThirdPersonState() {
        auto* camera = RE::PlayerCamera::GetSingleton();
        if (!camera || !camera->currentState || camera->currentState->id != RE::CameraStates::kThirdPerson) {
            return nullptr;
        }
        return static_cast<RE::ThirdPersonState*>(camera->currentState.get());
    }

    // Updates fJumpFallHeightMin to match the player's current scale so that
    // fall damage thresholds feel natural for a larger actor. Called from the
    // per-frame hook (throttled). Restores vanilla value when scale is ~1.0
    // or fall-height scaling is disabled.
    void UpdateFallHeightForScale(float a_scale) {
        auto* gs = RE::GameSettingCollection::GetSingleton();
        if (!gs) {
            return;
        }
        auto* setting = gs->GetSetting("fJumpFallHeightMin");
        if (!setting) {
            return;
        }
        if (g_fallHeightScaleEnabled) {
            setting->data.f = kVanillaFallHeightMin * a_scale;
        } else {
            setting->data.f = kVanillaFallHeightMin;
        }
    }

    class ThirdPersonStateHook {
    public:
        static void Install() {
            REL::Relocation<std::uintptr_t> vtbl{ RE::VTABLE_ThirdPersonState[0] };
            _UpdateRotation = vtbl.write_vfunc(0xE, &UpdateRotation);
            REX::INFO(
                "ThirdPersonState::UpdateRotation hooked (autoAdjust={}, boostPerExtraScale={}, "
                "offsetXGrowthInfluence={}, offsetZHeightBoost={}, fallHeightScale={}).",
                g_autoAdjustEnabled,
                g_boostPerExtraScale,
                g_offsetXGrowthInfluence,
                g_offsetZHeightBoost,
                g_fallHeightScaleEnabled);
        }

    private:
        static void UpdateRotation(RE::ThirdPersonState* a_this) {
            // Run vanilla's own logic first so all normal behavior (camera
            // collision, smoothing, etc) still happens as a base.
            _UpdateRotation(a_this);

            const float scale = GetPlayerScale();

            // Throttled work (~once/sec at 60fps): diagnostic logging and
            // fall-height GameSetting update. Both are cheap reads/writes but
            // there's no need to hammer them every frame.
            static int frameCounter = 0;
            if (++frameCounter >= 60) {
                frameCounter = 0;
                REX::INFO(
                    "diag: scale={} autoAdjust={} zoom(target/current)={}/{}  pos=({},{},{})",
                    scale,
                    g_autoAdjustEnabled,
                    a_this->targetZoomOffset,
                    a_this->currentZoomOffset,
                    a_this->posOffsetExpected.x,
                    a_this->posOffsetExpected.y,
                    a_this->posOffsetExpected.z);
                UpdateFallHeightForScale(scale);
            }

            if (!g_autoAdjustEnabled) {
                // Full vanilla passthrough: don't touch anything further,
                // so manual mouse-wheel zoom works exactly as normal.
                return;
            }

            // Force the deterministic, scale-correct value every frame.
            // Never reads back its own previous output, so there is no
            // compounding/runaway risk, and any stuck/corrupted value
            // (e.g. baked into a save from an earlier bad tuning pass) is
            // overwritten immediately rather than preserved.
            float zoom;
            RE::NiPoint3 pos;
            ComputeExpected(scale, zoom, pos);
            a_this->targetZoomOffset = zoom;
            a_this->currentZoomOffset = zoom;
            a_this->posOffsetExpected = pos;
            a_this->posOffsetActual = pos;
        }

        static inline REL::Relocation<decltype(UpdateRotation)> _UpdateRotation;
    };

    // ------------------------------------------------------------------
    // Papyrus bindings, so the existing "Werewolf Growth Reborn" MCM menu
    // (WGRMCMScript.psc) can expose live sliders/toggle/buttons for these
    // tunables instead of requiring an ini edit + restart.
    // ------------------------------------------------------------------
    namespace Papyrus {
        float GetBoostPerExtraScale(RE::StaticFunctionTag*) {
            return g_boostPerExtraScale;
        }

        void SetBoostPerExtraScale(RE::StaticFunctionTag*, float a_value) {
            g_boostPerExtraScale = a_value;
        }

        float GetOffsetXGrowthInfluence(RE::StaticFunctionTag*) {
            return g_offsetXGrowthInfluence;
        }

        void SetOffsetXGrowthInfluence(RE::StaticFunctionTag*, float a_value) {
            g_offsetXGrowthInfluence = a_value;
        }

        float GetOffsetZHeightBoost(RE::StaticFunctionTag*) {
            return g_offsetZHeightBoost;
        }

        void SetOffsetZHeightBoost(RE::StaticFunctionTag*, float a_value) {
            g_offsetZHeightBoost = a_value;
        }

        bool GetFallHeightScaleEnabled(RE::StaticFunctionTag*) {
            return g_fallHeightScaleEnabled;
        }

        void SetFallHeightScaleEnabled(RE::StaticFunctionTag*, bool a_value) {
            g_fallHeightScaleEnabled = a_value;
            // Apply immediately rather than waiting for the next throttled frame.
            UpdateFallHeightForScale(GetPlayerScale());
            REX::INFO("Fall-height scaling set to {} via MCM.", a_value);
        }

        bool GetAutoAdjustEnabled(RE::StaticFunctionTag*) {
            return g_autoAdjustEnabled;
        }

        void SetAutoAdjustEnabled(RE::StaticFunctionTag*, bool a_value) {
            g_autoAdjustEnabled = a_value;
            REX::INFO("Auto-adjust set to {} via MCM.", a_value);
        }

        // One-shot: snap the live camera to Skyrim's true unmodified
        // default, ignoring current scale entirely. Primarily useful to
        // manually recover a camera that got stuck at a bad distance
        // (e.g. from a save contaminated by earlier over-aggressive
        // tuning).
        //
        // IMPORTANT: auto-adjust is turned OFF first. If we left it on,
        // the per-frame hook would overwrite whatever we just wrote within
        // one frame (~16 ms at 60 fps), making this button a visible no-op.
        // The MCM toggle is a Papyrus-side UI element; the caller (MCM script)
        // must call GetAutoAdjustEnabled() after this returns and refresh the
        // toggle display accordingly (ForcePageReset or SetToggleOptionValueST).
        void ResetToTrueDefault(RE::StaticFunctionTag*) {
            auto* tps = GetActiveThirdPersonState();
            if (!tps) {
                REX::ERROR("ResetToTrueDefault: player is not currently in a third-person camera state.");
                return;
            }
            // Disable auto-adjust so the hook won't overwrite these values
            // on the very next frame.
            g_autoAdjustEnabled = false;
            tps->targetZoomOffset = kVanillaZoomOffset;
            tps->currentZoomOffset = kVanillaZoomOffset;
            tps->posOffsetExpected = kVanillaPosOffset;
            tps->posOffsetActual = kVanillaPosOffset;
            REX::INFO("ResetToTrueDefault applied via MCM (auto-adjust disabled).");
        }

        // One-shot: snap the live camera to whatever this plugin currently
        // computes as correct for the player's *current* scale (the same
        // value auto-adjust would apply each frame).
        //
        // IMPORTANT: auto-adjust is turned OFF after applying the snap.
        // If left on, the hook would continue overwriting every frame anyway
        // (identical values, but the user gets no manual control). Turning it
        // off here makes the "apply once" semantic meaningful: the camera
        // jumps to the scale-correct position, then stays there until the
        // user manually scrolls or turns auto-adjust back on.
        // The MCM toggle must be refreshed by the caller after this returns.
        void ResetToCurrentExpected(RE::StaticFunctionTag*) {
            auto* tps = GetActiveThirdPersonState();
            if (!tps) {
                REX::ERROR("ResetToCurrentExpected: player is not currently in a third-person camera state.");
                return;
            }
            const float scale = GetPlayerScale();
            float zoom;
            RE::NiPoint3 pos;
            ComputeExpected(scale, zoom, pos);
            tps->targetZoomOffset = zoom;
            tps->currentZoomOffset = zoom;
            tps->posOffsetExpected = pos;
            tps->posOffsetActual = pos;
            // Disable auto-adjust so the user gets manual scroll control
            // after the one-shot snap, rather than the hook immediately
            // locking the camera back to the same position each frame.
            g_autoAdjustEnabled = false;
            REX::INFO("ResetToCurrentExpected applied via MCM (scale={}, auto-adjust disabled).", scale);
        }

        bool RegisterFuncs(RE::BSScript::IVirtualMachine* a_vm) {
            a_vm->RegisterFunction("GetBoostPerExtraScale", "WGRCameraFix", GetBoostPerExtraScale);
            a_vm->RegisterFunction("SetBoostPerExtraScale", "WGRCameraFix", SetBoostPerExtraScale);
            a_vm->RegisterFunction("GetOffsetXGrowthInfluence", "WGRCameraFix", GetOffsetXGrowthInfluence);
            a_vm->RegisterFunction("SetOffsetXGrowthInfluence", "WGRCameraFix", SetOffsetXGrowthInfluence);
            a_vm->RegisterFunction("GetOffsetZHeightBoost", "WGRCameraFix", GetOffsetZHeightBoost);
            a_vm->RegisterFunction("SetOffsetZHeightBoost", "WGRCameraFix", SetOffsetZHeightBoost);
            a_vm->RegisterFunction("GetAutoAdjustEnabled", "WGRCameraFix", GetAutoAdjustEnabled);
            a_vm->RegisterFunction("SetAutoAdjustEnabled", "WGRCameraFix", SetAutoAdjustEnabled);
            a_vm->RegisterFunction("GetFallHeightScaleEnabled", "WGRCameraFix", GetFallHeightScaleEnabled);
            a_vm->RegisterFunction("SetFallHeightScaleEnabled", "WGRCameraFix", SetFallHeightScaleEnabled);
            a_vm->RegisterFunction("ResetToTrueDefault", "WGRCameraFix", ResetToTrueDefault);
            a_vm->RegisterFunction("ResetToCurrentExpected", "WGRCameraFix", ResetToCurrentExpected);
            return true;
        }
    }

    // ------------------------------------------------------------------
    // SKSE cosave persistence, so values set live via the MCM survive
    // save/reload instead of resetting to the ini/compiled-in defaults
    // every time the game restarts.
    // ------------------------------------------------------------------
    namespace Serialization {
        constexpr std::uint32_t kRecordType = 'WGRC';
        constexpr std::uint32_t kRecordVersion = 3;

        void SaveCallback(SKSE::SerializationInterface* a_intfc) {
            if (!a_intfc->OpenRecord(kRecordType, kRecordVersion)) {
                REX::ERROR("Failed to open WGRCameraFix cosave record for writing.");
                return;
            }
            a_intfc->WriteRecordData(g_boostPerExtraScale);
            a_intfc->WriteRecordData(g_offsetXGrowthInfluence);
            a_intfc->WriteRecordData(g_offsetZHeightBoost);
            const std::uint8_t autoAdjust = g_autoAdjustEnabled ? 1 : 0;
            a_intfc->WriteRecordData(autoAdjust);
            const std::uint8_t fallScale = g_fallHeightScaleEnabled ? 1 : 0;
            a_intfc->WriteRecordData(fallScale);
        }

        void LoadCallback(SKSE::SerializationInterface* a_intfc) {
            std::uint32_t type;
            std::uint32_t version;
            std::uint32_t length;
            while (a_intfc->GetNextRecordInfo(type, version, length)) {
                if (type != kRecordType) {
                    continue;
                }
                a_intfc->ReadRecordData(g_boostPerExtraScale);
                if (version >= 3) {
                    a_intfc->ReadRecordData(g_offsetXGrowthInfluence);
                    a_intfc->ReadRecordData(g_offsetZHeightBoost);
                } else {
                    // Version 2 had a single OffsetGrowthInfluence; migrate X from it,
                    // Z defaults to the new additive default.
                    float legacy = 0.35f;
                    a_intfc->ReadRecordData(legacy);
                    g_offsetXGrowthInfluence = legacy;
                    g_offsetZHeightBoost = 100.0f;
                }
                if (version >= 2) {
                    std::uint8_t autoAdjust = 1;
                    a_intfc->ReadRecordData(autoAdjust);
                    g_autoAdjustEnabled = autoAdjust != 0;
                }
                if (version >= 3) {
                    std::uint8_t fallScale = 1;
                    a_intfc->ReadRecordData(fallScale);
                    g_fallHeightScaleEnabled = fallScale != 0;
                }
            }
        }
    }
}

SKSE_PLUGIN_VERSION = []() {
    SKSE::PluginVersionData v;
    v.PluginVersion({1, 0, 0, 0});
    v.PluginName("WGRCameraFix");
    v.AuthorName("wgr-camera-fix");
    v.UsesAddressLibrary();
    v.UsesNoStructs();
    return v;
}();

SKSE_PLUGIN_LOAD(const SKSE::LoadInterface* a_skse) {
    SKSE::Init(a_skse, { .log = true, .logName = "WGRCameraFix" });
    REX::INFO("WGR Camera Fix is loading...");

    LoadSettings();

    if (!SKSE::GetPapyrusInterface()->Register(Papyrus::RegisterFuncs)) {
        REX::ERROR("Failed to register Papyrus functions.");
    }

    auto* serialization = SKSE::GetSerializationInterface();
    serialization->SetUniqueID(Serialization::kRecordType);
    serialization->SetSaveCallback(Serialization::SaveCallback);
    serialization->SetLoadCallback(Serialization::LoadCallback);

    auto messaging = SKSE::GetMessagingInterface();
    messaging->RegisterListener("SKSE", [](SKSE::MessagingInterface::Message* a_msg) {
        // Wait for all game data to be loaded before touching any RTTI/vtables.
        if (a_msg->type == SKSE::MessagingInterface::kDataLoaded) {
            ThirdPersonStateHook::Install();
        }
    });

    REX::INFO("WGR Camera Fix has finished loading.");
    return true;
}
