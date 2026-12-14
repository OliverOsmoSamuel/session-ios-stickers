// Copyright © 2023 Rangeproof Pty Ltd. All rights reserved.

import SwiftUI
import Combine
import SessionUIKit
import SessionNetworkingKit
import SessionMessagingKit
import SignalUtilitiesKit
import SessionUtilitiesKit

enum PNMode {
    case localAlerts
    case muted
}

struct PNModeScreen: View {
    @EnvironmentObject var host: HostWrapper
    
    @State private var currentSelection: PNMode = .localAlerts
    
    private let dependencies: Dependencies
    fileprivate let initialFlow: Onboarding.Flow
    
    public init(initialFlow: Onboarding.Flow, using dependencies: Dependencies) {
        self.dependencies = dependencies
        self.initialFlow = initialFlow
    }
    
    let options: [PNOptionView.Info] = [
        PNOptionView.Info(
            mode: .localAlerts,
            title: "Local notifications",
            explanation: "Get alerts when this app finds new messages. iOS decides when to check in the background, so alerts can be delayed.",
            isRecommended: true,
            accessibility: Accessibility(
                identifier: "Local notifications button",
                label: "Local notifications button"
            )
        ),
        PNOptionView.Info(
            mode: .muted,
            title: "Off",
            explanation: "Keep this app quiet if stock Session already alerts you.",
            isRecommended: false,
            accessibility: Accessibility(
                identifier: "Mute notifications button",
                label: "Mute notifications button"
            )
        )
    ]
    
    var body: some View {
        ZStack(alignment: .center) {
            ThemeColor(.backgroundPrimary).ignoresSafeArea()
            
            VStack(
                alignment: .leading,
                spacing: Values.mediumSpacing
            ) {
                Spacer()
                
                Text("notificationsMessage".localized())
                    .bold()
                    .font(.system(size: Values.veryLargeFontSize))
                    .foregroundColor(themeColor: .textPrimary)
                
                Text("This setting only affects Session Stickers. Instant push is unavailable in this unofficial build.")
                .font(.system(size: Values.smallFontSize))
                .foregroundColor(themeColor: .textPrimary)
                .padding(.vertical, Values.mediumSpacing)
                
                VStack(
                    alignment: .leading,
                    spacing: Values.mediumSpacing)
                {
                    ForEach(
                        0...(options.count - 1),
                        id: \.self
                    ) { index in
                        PNOptionView(
                            currentSelection: $currentSelection,
                            info: options[index]
                        )
                        .accessibility(options[index].accessibility)
                    }
                }
                
                Spacer()
            }
            .padding(.horizontal, Values.veryLargeSpacing)
            .padding(.bottom, Values.massiveSpacing + Values.largeButtonHeight)
            
            VStack() {
                Spacer()
                
                Button {
                    register()
                } label: {
                    Text("theContinue".localized())
                        .bold()
                        .font(.system(size: Values.smallFontSize))
                        .foregroundColor(themeColor: .sessionButton_text)
                        .frame(
                            maxWidth: .infinity,
                            maxHeight: Values.largeButtonHeight,
                            alignment: .center
                        )
                        .overlay(
                            Capsule()
                                .stroke(themeColor: .sessionButton_border)
                        )
                }
                .accessibility(
                    Accessibility(
                        identifier: "Continue",
                        label: "Continue"
                    )
                )
                .padding(.horizontal, Values.massiveSpacing)
            }
            .padding(.vertical, Values.mediumSpacing)
        }
    }
    
    private func register() {
        Task(priority: .userInitiated) { [initialFlow, dependencies] in
            await dependencies[singleton: .onboarding].setUseAPNS(false)
            ForkAlerts.save(enabled: currentSelection == .localAlerts, using: dependencies)
            if currentSelection == .localAlerts {
                await dependencies[singleton: .notificationsManager].registerSystemNotificationSettings()
            }
            
            /// If we are registering then we can just continue on
            guard initialFlow != .register else {
                return await completeRegistration()
            }
            
            /// Check if we already have a profile name (ie. profile retrieval completed while waiting on this screen)
            guard await dependencies[singleton: .onboarding].displayName.first() != nil else {
                /// If we have one then we can go straight to the home screen
                return await self.completeRegistration()
            }
            
            /// If we don't have one then show a loading indicator and try to retrieve the existing name
            await MainActor.run {
                let viewController: SessionHostingViewController = SessionHostingViewController(
                    rootView: LoadingScreen(initialFlow: initialFlow, using: dependencies)
                )
                viewController.setUpNavBarSessionIcon()
                self.host.controller?.navigationController?.pushViewController(viewController, animated: true)
            }
        }
    }
    
    private func completeRegistration() async {
        let shouldSyncPushTokens: Bool = await dependencies[singleton: .onboarding].useAPNS
        
        do { try await dependencies[singleton: .onboarding].completeRegistration() }
        catch {
            /// Nothing was written (either registration refused to overwrite an existing account, or storing the identity
            /// failed) - don't navigate to the home screen, which would present it as if the registration had worked
            return await MainActor.run { [dependencies] in
                Onboarding.showRegistrationRefusedAlert(for: error, using: dependencies)
            }
        }
        
        /// Trigger the `SyncPushTokensJob` directly as we don't want to wait for paths to build before
        /// requesting the permission from the user
        if shouldSyncPushTokens {
            Task.detached(priority: .userInitiated) { [dependencies] in
                try? await SyncPushTokensJob.run(uploadOnlyIfStale: false, using: dependencies)
            }
        }
        
        await MainActor.run {
            let homeVC: HomeVC = HomeVC(using: dependencies)
            dependencies[singleton: .app].setHomeViewController(homeVC)
            self.host.controller?.navigationController?.setViewControllers([ homeVC ], animated: true)
        }
    }
}

struct PNOptionView: View {
    
    struct Info {
        let mode: PNMode
        let title: String
        let explanation: String
        let isRecommended: Bool
        let accessibility: Accessibility
    }
    
    @Binding var currentSelection: PNMode
    
    let info: Info
    
    static let cornerRadius: CGFloat = 8
    static let radioBorderSize: CGFloat = 22
    static let radioSelectionSize: CGFloat = 17
    
    var body: some View {
        HStack(
            spacing: Values.largeSpacing
        ) {
            VStack(
                alignment: .leading,
                spacing: Values.smallSpacing
            ) {
                Text(info.title)
                    .bold()
                    .font(.system(size: Values.mediumFontSize))
                    .foregroundColor(themeColor: .textPrimary)
                
                Text(info.explanation)
                    .font(.system(size: Values.verySmallFontSize))
                    .foregroundColor(themeColor: .textPrimary)
                    .frame(
                        maxWidth: .infinity,
                        alignment: .leading
                    )
                
                if info.isRecommended {
                    Text("recommended".localized())
                        .bold()
                        .font(.system(size: Values.smallFontSize))
                        .foregroundColor(themeColor: .primary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.all, Values.mediumSpacing)
            .overlay(
                RoundedRectangle(cornerRadius: Self.cornerRadius)
                    .stroke(themeColor: .borderSeparator)
            )
            
            ZStack(alignment: .center) {
                Circle()
                    .stroke(themeColor: .textPrimary)
                    .frame(
                        width: Self.radioBorderSize,
                        height: Self.radioBorderSize
                    )
                
                if currentSelection == info.mode {
                    Circle()
                        .fill(themeColor: .primary)
                        .frame(
                            width: Self.radioSelectionSize,
                            height: Self.radioSelectionSize
                        )
                }
            }
            .accessibility(info.accessibility)
        }
        .frame(
            maxWidth: .infinity
        )
        .contentShape(Rectangle())
        .onTapGesture {
            currentSelection = info.mode
        }
    }
}

struct PNModeView_Previews: PreviewProvider {
    static var previews: some View {
        PNModeScreen(initialFlow: .register, using: Dependencies.createEmpty())
    }
}
