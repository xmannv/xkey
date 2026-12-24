//
//  VNEngineSettings.swift
//  XKey
//
//  Settings structure for VNEngine
//

import Foundation

extension VNEngine {
    
    /// Settings structure for configuring the engine
    struct EngineSettings {
        // Basic settings
        var inputMethod: InputMethod = .telex
        var codeTable: CodeTable = .unicode
        var modernStyle: Bool = true
        var spellCheckEnabled: Bool = true
        
        // Advanced features
        var quickTelexEnabled: Bool = true
        var quickStartConsonantEnabled: Bool = false
        var quickEndConsonantEnabled: Bool = false
        var upperCaseFirstChar: Bool = false
        var capitalizeOnlyAfterSpace: Bool = true   // Only capitalize after . ? ! when followed by a space (newline still always caps)
        var restoreIfWrongSpelling: Bool = true
        var skipRestoreForUppercaseVietnameseAbbreviations: Bool = false
        var undoTypingAfterMarkCancel: Bool = false

        var customConsonants: Set<UInt16> = []
        
        // Macro settings
        var macroEnabled: Bool = false
        var macroInEnglishMode: Bool = false
        var autoCapsMacro: Bool = false
        var addSpaceAfterMacro: Bool = false
        
        // Smart switch
        var smartSwitchEnabled: Bool = false
    }
    
    /// Update engine settings
    func updateSettings(_ settings: EngineSettings) {
        // Map InputMethod to vInputType
        switch settings.inputMethod {
        case .telex:
            vInputType = 0
        case .vni:
            vInputType = 1
        case .simpleTelex1:
            vInputType = 2
        case .simpleTelex2:
            vInputType = 3
        case .adaptive:
            vInputType = 0   // base type; per-keystroke effectiveType overrides (boundary translation)
        }
        vAdaptiveEnabled = (settings.inputMethod == .adaptive)
        
        // Map CodeTable to vCodeTable
        vCodeTable = settings.codeTable.rawValue
        
        // Basic settings
        vUseModernOrthography = settings.modernStyle ? 1 : 0
        vCheckSpelling = settings.spellCheckEnabled ? 1 : 0
        useSpellCheckingBefore = settings.spellCheckEnabled  // Sync internal state to prevent restoration to old value
        
        // Advanced features
        vQuickTelex = settings.quickTelexEnabled ? 1 : 0
        vQuickStartConsonant = settings.quickStartConsonantEnabled ? 1 : 0
        vQuickEndConsonant = settings.quickEndConsonantEnabled ? 1 : 0
        // Clear any pending auto-capitalize status when feature is toggled off,
        // so stale status from before the toggle doesn't leak into future typing
        // if the feature is later re-enabled.
        if !settings.upperCaseFirstChar {
            upperCaseStatus = 0
        }
        vUpperCaseFirstChar = settings.upperCaseFirstChar ? 1 : 0
        vUpperCaseRequireSpace = settings.capitalizeOnlyAfterSpace ? 1 : 0
        vRestoreIfWrongSpelling = settings.restoreIfWrongSpelling ? 1 : 0
        vSkipRestoreForUppercaseVietnameseAbbreviations = settings.skipRestoreForUppercaseVietnameseAbbreviations ? 1 : 0
        vUndoAfterMarkCancel = settings.undoTypingAfterMarkCancel ? 1 : 0

        vCustomConsonants = settings.customConsonants
        
        // Macro settings
        vUseMacro = settings.macroEnabled ? 1 : 0
        vUseMacroInEnglishMode = settings.macroInEnglishMode ? 1 : 0
        vAutoCapsMacro = settings.autoCapsMacro ? 1 : 0
        vAddSpaceAfterMacro = settings.addSpaceAfterMacro ? 1 : 0
        
        // Smart switch
        vUseSmartSwitchKey = settings.smartSwitchEnabled ? 1 : 0
    }
    
    /// Get current settings
    var settings: EngineSettings {
        var settings = EngineSettings()
        
        // Map vInputType to InputMethod
        if vAdaptiveEnabled {
            settings.inputMethod = .adaptive
        } else {
            switch vInputType {
            case 0:
                settings.inputMethod = .telex
            case 1:
                settings.inputMethod = .vni
            case 2:
                settings.inputMethod = .simpleTelex1
            case 3:
                settings.inputMethod = .simpleTelex2
            default:
                settings.inputMethod = .telex
            }
        }
        
        // Map vCodeTable to CodeTable
        settings.codeTable = CodeTable(rawValue: vCodeTable) ?? .unicode
        
        // Basic settings
        settings.modernStyle = vUseModernOrthography == 1
        settings.spellCheckEnabled = vCheckSpelling == 1
        
        // Advanced features
        settings.quickTelexEnabled = vQuickTelex == 1
        settings.quickStartConsonantEnabled = vQuickStartConsonant == 1
        settings.quickEndConsonantEnabled = vQuickEndConsonant == 1
        settings.upperCaseFirstChar = vUpperCaseFirstChar == 1
        settings.capitalizeOnlyAfterSpace = vUpperCaseRequireSpace == 1
        settings.restoreIfWrongSpelling = vRestoreIfWrongSpelling == 1
        settings.skipRestoreForUppercaseVietnameseAbbreviations = vSkipRestoreForUppercaseVietnameseAbbreviations == 1
        settings.undoTypingAfterMarkCancel = vUndoAfterMarkCancel == 1
        settings.customConsonants = vCustomConsonants
        
        // Macro settings
        settings.macroEnabled = vUseMacro == 1
        settings.macroInEnglishMode = vUseMacroInEnglishMode == 1
        settings.autoCapsMacro = vAutoCapsMacro == 1
        settings.addSpaceAfterMacro = vAddSpaceAfterMacro == 1
        
        // Smart switch
        settings.smartSwitchEnabled = vUseSmartSwitchKey == 1
        
        return settings
    }
}
