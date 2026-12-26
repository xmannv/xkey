//
//  AppearanceSection.swift
//  XKey
//
//  Shared Appearance Settings Section
//

import SwiftUI

struct AppearanceSection: View {
    @ObservedObject var viewModel: PreferencesViewModel
    @State private var showRestartAlert = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SettingsGroup(title: "Thanh menu") {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Biểu tượng menubar:")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(MenuBarIconStyle.allCases, id: \.self) { style in
                                SettingsRadioButton(
                                    title: LocalizedStringKey(style.displayName),
                                    isSelected: viewModel.preferences.menuBarIconStyle == style
                                ) {
                                    viewModel.preferences.menuBarIconStyle = style
                                }
                            }
                        }
                        .padding(.leading, 8)

                        Text("Emoji sẽ hiển thị 🇻🇳 khi ở tiếng Việt và 🇬🇧 khi ở tiếng Anh.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                
                SettingsGroup(title: "Dock") {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("Hiển thị biểu tượng trên thanh Dock", isOn: $viewModel.preferences.showDockIcon)
                        
                        Text("Khi bật, XKey sẽ hiển thị icon trên Dock như các ứng dụng thông thường")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                
                SettingsGroup(title: "Cảnh báo Secure Input") {
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("Vị trí hiển thị:", selection: $viewModel.preferences.secureInputToastPosition) {
                            ForEach(OverlayPosition.screenPositions, id: \.self) { position in
                                Text(LocalizedStringKey(position.displayName)).tag(position)
                            }
                        }
                        .pickerStyle(.menu)
                        .fixedSize()
                        .onChange(of: viewModel.preferences.secureInputToastPosition) { position in
                            SecureInputOverlay.shared.preview(at: position)
                        }

                        Text("Cảnh báo hiện khi một ứng dụng bật Secure Input khiến XKey không nhận được phím.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                
                SettingsGroup(title: "Ngôn ngữ") {
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("", selection: $viewModel.preferences.appLanguage) {
                            ForEach(AppLanguage.allCases, id: \.self) { lang in
                                Text(lang.displayName).tag(lang)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.radioGroup)
                        .onChange(of: viewModel.preferences.appLanguage) { _ in
                            viewModel.save()
                            showRestartAlert = true
                        }
                    }
                }
                .alert(String(localized: "Khởi động lại XKey?"), isPresented: $showRestartAlert) {
                    Button(String(localized: "Khởi động lại"), role: .destructive) {
                        restartApp()
                    }
                    Button(String(localized: "Để sau"), role: .cancel) {}
                } message: {
                    Text("Ngôn ngữ mới sẽ được áp dụng sau khi khởi động lại ứng dụng.")
                }

                SettingsGroup(title: "Khởi động") {
                    Toggle("Khởi động cùng hệ thống", isOn: $viewModel.preferences.startAtLogin)
                    Toggle("Tự động kiểm tra bản cập nhật", isOn: $viewModel.preferences.autoCheckForUpdates)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
    }

    private func restartApp() {
        let bundlePath = Bundle.main.bundleURL.path
        let pid = ProcessInfo.processInfo.processIdentifier
        // Pass bundle path as argv $1 (not string interpolated) so paths with quotes/$ are safe.
        let script = """
        while kill -0 \(pid) 2>/dev/null; do
            sleep 0.1
        done
        open "$1"
        """
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/bash")
        task.arguments = ["-c", script, "--", bundlePath]
        do {
            try task.run()
        } catch {
            NSLog("XKey restartApp: failed to launch relaunch helper: \(error)")
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            exit(0)
        }
    }
}
