//
//  SettingsView+Tabs.swift
//  coderpad
//

// swiftlint:disable file_length

import SwiftUI

extension SettingsView {
    var generalTab: some View {
        Form {
            // Launch-at-login is macOS-only (SMAppService); no iPad equivalent.
            #if os(macOS)
                Section {
                    Toggle(isOn: $launchAtLogin) {
                        Label("Launch at login", systemImage: "power")
                            .foregroundStyle(Color.primary)
                    }
                    .onChange(of: launchAtLogin) { _, enabled in
                        // The rollback assignment below re-runs this handler with
                        // the real service state; skip that no-op pass so it can't
                        // clear the error the failed attempt just surfaced (#773).
                        guard enabled != LoginItem.isEnabled else { return }

                        do {
                            try LoginItem.setEnabled(enabled)
                            loginItemError = nil
                        } catch {
                            // Registration failed: snap the toggle back to the real
                            // state and surface why.
                            launchAtLogin = LoginItem.isEnabled
                            loginItemError = error.localizedDescription
                        }
                    }
                } header: {
                    Text("Startup")
                } footer: {
                    if let loginItemError {
                        Text(loginItemError).foregroundStyle(.red)
                    }
                }
            #endif

            Section("Look and Feel") {
                appearanceSetting
            }

            // Dock / menu-bar presence is macOS-only. The active-pad badge is shared,
            // but each platform names the surface users actually see.
            #if os(macOS)
                Section("App Presence") {
                    Picker(selection: $presence) {
                        ForEach(AppPresence.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    } label: {
                        Label("Show PadBuddy in", systemImage: "macwindow")
                            .foregroundStyle(Color.primary)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: presence) { _, _ in
                        // Switch the activation policy immediately; the menu-bar icon follows
                        // the same preference via the MenuBarExtra's isInserted binding.
                        GeneralSettings.applyDockVisibility()
                    }
                }
            #endif

            badgeSettingsSection

            Section {
                Toggle("Sync accounts with iCloud Keychain", isOn: $accountSyncEnabled)
            } footer: {
                Text("""
                Includes Interview and Screen keys. Turning off keeps copies. Enable and reopen PadBuddy to sync.
                """)
            }

            Section {
                Toggle(isOn: $spotlightIndexing) {
                    Label("Make pads and questions searchable in Spotlight", systemImage: "magnifyingglass")
                }
                .onChange(of: spotlightIndexing) { _, isOn in
                    updateSpotlightIndexing(isOn)
                }
            } header: {
                Text("Search")
            } footer: {
                Text("Indexed on this device only. Pad and question titles can include candidate names.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle(isOn: $includeIdentitiesInPadExports) {
                    Label("Include identities in pad exports", systemImage: "person.text.rectangle")
                }
                Toggle(isOn: $showAccountEmailsInSectionHeaders) {
                    Label("Show account emails in section headers", systemImage: "envelope")
                }
            } header: {
                Text("Data and Privacy")
            } footer: {
                Text("Off by default. Exports and shared-screen account headers can expose names or email addresses.")
                    .foregroundStyle(.secondary)
            }

            whiteboardCacheSettingsSection
            backgroundRefreshFailuresSection
            restoredStateSection
            Section {
                Toggle(isOn: $notifyOnPadUpdates) {
                    Label("Notify me when pads update", systemImage: "bell")
                }
                .onChange(of: notifyOnPadUpdates) { _, enabled in
                    handleNotificationPreference(enabled)
                }
                if notifyOnPadUpdates {
                    Toggle(isOn: $hidePadTitlesInNotifications) {
                        Label("Hide pad titles in alerts", systemImage: "eye.slash")
                    }
                    Picker(selection: $notificationPreviewAccountID) {
                        ForEach(store.accounts) { account in
                            Text(account.name).tag(Optional(account.id))
                        }
                    } label: {
                        Label("Preview account", systemImage: "person.crop.circle")
                    }
                    Button {
                        sendTestNotification()
                    } label: {
                        Label("Send Test Notification", systemImage: "paperplane")
                    }
                    .disabled(isSendingTestNotification)
                    if let notificationTestMessage {
                        Text(notificationTestMessage)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Notifications")
            } footer: {
                if notificationPermissionDenied {
                    Text("Notifications are denied in System Settings. Allow PadBuddy notifications, then try again.")
                        .foregroundStyle(.red)
                } else {
                    Text(notifyOnPadUpdates
                        ? "Alerts when pads gain activity while PadBuddy is in the background. "
                        + "Pad titles can include candidate names, and alerts appear on the lock screen."
                        : "Alerts when pads gain activity while PadBuddy is in the background.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .modifier(RestoredStateConfirmationModifier(
            isPresented: $confirmResetRestoredState,
            message: $restoredStateResetMessage
        ))
        // Re-sync with the system in case the login item changed outside the app.
        .onAppear {
            launchAtLogin = LoginItem.isEnabled
            notificationPreviewAccountID = notificationPreviewAccountID ?? store.accounts.first?.id
        }
    }

    private func updateSpotlightIndexing(_ isOn: Bool) {
        guard isOn else {
            SpotlightIndexer.clearAll()
            return
        }

        SpotlightIndexer.seedFromCaches()
    }

    @ViewBuilder
    var appearanceSetting: some View {
        #if os(macOS)
            LabeledContent {
                AppearancePicker(selection: appearanceSchemeBinding)
            } label: {
                Label("Appearance", systemImage: "circle.lefthalf.filled")
                    .foregroundStyle(Color.primary)
            }
        #else
            if horizontalSizeClass == .compact {
                Picker(selection: $appearance) {
                    ForEach(AppAppearance.allCases) { option in
                        Text(option.label).tag(option)
                    }
                } label: {
                    Label("Appearance", systemImage: "circle.lefthalf.filled")
                }
            } else {
                LabeledContent {
                    AppearancePicker(selection: appearanceSchemeBinding)
                } label: {
                    Label("Appearance", systemImage: "circle.lefthalf.filled")
                }
            }
        #endif
    }

    /// Mail-style account master-detail layout: `HSplitView` on macOS and an
    /// `HStack` on regular-width iPad, which has no draggable split view.
    @ViewBuilder private var accountsSplit: some View {
        #if os(macOS)
            HSplitView {
                accountsSidebar
                    .frame(minWidth: 200, idealWidth: 220, maxWidth: 320)
                accountDetail
                    .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
            }
        #elseif os(visionOS)
            // Avoid clipping desktop-width columns inside a regular-size-class form sheet.
            compactAccountsView
        #else
            if horizontalSizeClass == .compact {
                compactAccountsView
            } else {
                HStack(spacing: 0) {
                    accountsSidebar
                        .frame(minWidth: 200, idealWidth: 220, maxWidth: 320)
                    accountDetail
                        .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        #endif
    }

    var accountsTab: some View {
        accountsSplit
            // Land on the active account so its settings are visible on open.
            .onAppear {
                if selectedAccountID == nil {
                    repairAccountSelection()
                }
            }
            .onChange(of: store.accounts.map(\.id)) { _, _ in
                repairAccountSelection()
            }
            // Adding happens in a modal sheet; Save commits and selects the new account.
            .sheet(item: $addingAccount) { account in
                AccountEditor(
                    initial: account,
                    onSave: { updated in
                        guard store.saveIfCredentialsUnique(updated) else { return false }

                        addingAccount = nil
                        selectedAccountID = updated.id
                        return true
                    },
                    onCancel: { addingAccount = nil }
                )
            }
    }

    #if !os(macOS)
        @ViewBuilder
        var compactAccountsView: some View {
            if store.accounts.isEmpty {
                accountDetailPlaceholder
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal)
            } else {
                List {
                    Section {
                        ForEach(store.accounts) { account in
                            NavigationLink {
                                compactAccountEditor(for: account.id)
                            } label: {
                                AccountRow(
                                    account: account,
                                    isCurrent: account.id == store.currentAccountID && !store.isMergedView
                                )
                            }
                        }
                    }

                    Section {
                        Button {
                            beginAddingAccount()
                        } label: {
                            Label("Add Account", systemImage: "plus")
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .navigationTitle("Accounts")
            }
        }

    #endif

    var accountsSidebar: some View {
        VStack(spacing: 0) {
            List(selection: $selectedAccountID) {
                ForEach(store.accounts) { account in
                    AccountRow(
                        account: account,
                        // In the merged "All Accounts" view no single account is
                        // current, so don't single one out (matches the menu bar).
                        isCurrent: account.id == store.currentAccountID && !store.isMergedView
                    )
                    .tag(account.id)
                    .accessibilityAddTraits(selectedAccountID == account.id ? .isSelected : [])
                }
            }
            .accessibilityLabel("Accounts")
            .listStyle(.plain)
            .scrollContentBackground(.hidden)

            Divider()

            sidebarToolbar
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
        }
    }

    var sidebarToolbar: some View {
        HStack(spacing: 2) {
            // A single Mail-style segmented add/remove control: a rounded pill holding
            // +/- split by a hairline divider, rather than two free-standing buttons.
            // Removal asks first (#772): deleting an account discards its stored API
            // key irreversibly, so the minus button gets the same confirmation as the
            // editor's own delete button.
            AddRemoveControl(
                onAdd: { beginAddingAccount() },
                onRemove: { accountPendingRemoval = selectedAccountID },
                canRemove: selectedAccountID != nil
            )

            Spacer()

            // The demo accounts now live behind magic API keys rather than a button:
            // typing `demo` (mock data) or `baddemo` (revoked key) into a new account's
            // key field summons them (#549). This keeps demo creation Release-safe for
            // first-run users and App Review (see the App Review notes) without a
            // bespoke control in the toolbar.
        }
        .alert(
            "Delete this account?",
            isPresented: .init(
                get: { accountPendingRemoval != nil },
                set: {
                    if !$0 {
                        accountPendingRemoval = nil
                    }
                }
            )
        ) {
            Button("Cancel", role: .cancel) {}
            Button("Delete Account", role: .destructive) {
                if let id = accountPendingRemoval {
                    store.remove(id: id)
                    if selectedAccountID == id {
                        selectedAccountID = nil
                    }
                }
                accountPendingRemoval = nil
            }
        } message: {
            Text("""
            \u{201C}\(pendingRemovalName)\u{201D} and its stored API key will be removed \
            from this Mac. Downloaded pads, questions, organization, quota, pad details, \
            recent-pad history, saved list state, and unfinished edits for this \
            account will also be deleted. This can\u{2019}t be undone.
            """)
        }
    }

    /// The display name for the account the sidebar minus button is about to remove.
    private var pendingRemovalName: String {
        accountPendingRemoval
            .flatMap { id in store.accounts.first { $0.id == id } }?.name ?? ""
    }

    @ViewBuilder
    var accountDetail: some View {
        if let id = selectedAccountID,
           let account = store.accounts.first(where: { $0.id == id }) {
            // Editing a saved account. `onUse` makes it the active account (Mail's
            // "Enable this account"); `.id(id)` reloads the draft when the selection
            // changes so edits don't bleed between accounts.
            //
            // Wrapped in a ScrollView so an editor that's taller for one account (more
            // rows once validated, banners, etc.) scrolls within a fixed pane rather
            // than pushing the whole window taller — which would otherwise shift the
            // sidebar's +/− toolbar each time the selection changed.
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    AccountEditor(
                        initial: account,
                        embedded: true,
                        isCurrent: id == store.currentAccountID && !store.isMergedView,
                        onUse: {
                            store.showAllAccounts = false
                            store.currentAccountID = id
                        },
                        onSave: { updated in store.saveIfCredentialsUnique(updated) },
                        onCancel: {},
                        onDelete: {
                            store.remove(id: id)
                            selectedAccountID = nil
                        },
                        // Persist icon/tint immediately, merging only those fields onto the
                        // saved account so unsaved edits to other fields aren't flushed too.
                        onAppearanceChange: { symbol, tint in
                            guard var account = store.accounts.first(where: { $0.id == id }) else { return }

                            account.iconSymbol = symbol
                            account.tintHex = tint
                            store.update(account)
                        },
                        onDirtyChange: { savedAccountEditDirty = $0 }
                    )
                }
                .id(id)
            }
        } else {
            accountDetailPlaceholder
        }
    }

    @ViewBuilder
    var accountDetailPlaceholder: some View {
        if store.accounts.isEmpty {
            #if os(visionOS)
                visionAccountEmptyState
            #else
                ContentUnavailableView {
                    Label("No Accounts Yet", systemImage: "plus")
                } description: {
                    Text("Add an account with a CoderPad Enterprise API key.")
                } actions: {
                    Button("Add Account") {
                        beginAddingAccount()
                    }
                    .buttonStyle(.borderedProminent)
                    // Surface where to obtain a key for someone who doesn't have one yet.
                    GetAPIKeyLink()
                        .font(.callout)
                }
            #endif
        } else {
            ContentUnavailableView {
                Label("No Account Selected", systemImage: "person.crop.circle")
            } description: {
                Text("Select an account from the sidebar to review its credentials, appearance, and integrations.")
            }
        }
    }
}
