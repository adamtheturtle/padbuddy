import Foundation

extension AppNavigation {
    @MainActor
    func routeNewQuestion(account: UUID? = nil) {
        let store = AccountsStore.shared
        guard let target = AppCreationAvailability.creationAccount(
            accounts: store.accounts, currentAccountID: store.currentAccountID, isMergedView: store.isMergedView,
            requestedAccountID: account, isOffline: NetworkMonitor.shared.isOffline
        ) else {
            unsupportedDeepLink = UUID()
            return
        }

        if account != nil {
            store.showAllAccounts = false
        }
        store.currentAccountID = target.id
        showQuestions(QuestionsRequest(startCreating: true))
    }
}
