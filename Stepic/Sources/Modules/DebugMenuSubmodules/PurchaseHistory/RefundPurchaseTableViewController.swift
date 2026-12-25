#if RELEASE
import StoreKit
import UIKit

final class RefundPurchaseAssembly: Assembly {
    func makeModule() -> UIViewController {
        RefundPurchaseTableViewController(provider: DebugPurchaseHistoryProvider())
    }
}

// MARK: - RefundPurchaseTableViewController: UITableViewController -

/// Lists purchases that are not refunded yet and opens the refund request form of Apple for the selected one.
final class RefundPurchaseTableViewController: UITableViewController {
    private static let cellReuseIdentifier = "RefundPurchaseTableViewCell"

    private let provider: DebugPurchaseHistoryProviderProtocol

    private var purchases = [DebugPurchase]()
    private var isRequestPresented = false
    private var loadTask: Task<Void, Never>?

    init(provider: DebugPurchaseHistoryProviderProtocol) {
        self.provider = provider
        super.init(style: .stepikInsetGrouped)
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.loadTask?.cancel()
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        self.title = "Choose Purchase for Refund"
        self.tableView.register(UITableViewCell.self, forCellReuseIdentifier: Self.cellReuseIdentifier)
        self.contentUnavailableConfiguration = UIContentUnavailableConfiguration.loading()
        self.loadPurchases()
    }

    // MARK: UITableViewDataSource

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        self.purchases.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: Self.cellReuseIdentifier, for: indexPath)
        let purchase = self.purchases[indexPath.row]

        var content = UIListContentConfiguration.subtitleCell()
        content.text = purchase.productID
        content.secondaryText = purchase.formattedDetails
        cell.contentConfiguration = content
        cell.accessoryType = .disclosureIndicator

        return cell
    }

    // MARK: UITableViewDelegate

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        self.requestRefund(for: self.purchases[indexPath.row])
    }

    // MARK: Private API

    private func loadPurchases() {
        self.loadTask = Task { [weak self, provider] in
            let purchases = await provider.fetchStoreKitPurchases()
                .merged(withSaved: provider.savedPurchase)
                .filter { !$0.isRefunded }

            guard !Task.isCancelled else {
                return
            }

            self?.display(purchases: purchases)
        }
    }

    private func display(purchases: [DebugPurchase]) {
        self.purchases = purchases
        self.tableView.reloadData()

        if purchases.isEmpty {
            var configuration = UIContentUnavailableConfiguration.empty()
            configuration.text = "No Purchases"
            configuration.secondaryText = "Buy a course in this build first."
            self.contentUnavailableConfiguration = configuration
        } else {
            self.contentUnavailableConfiguration = nil
        }
    }

    private func requestRefund(for purchase: DebugPurchase) {
        guard !self.isRequestPresented,
              let scene = self.view.window?.windowScene else {
            return
        }

        self.isRequestPresented = true

        Task {
            defer { self.isRequestPresented = false }

            do {
                let status = try await Transaction.beginRefundRequest(for: purchase.transactionID, in: scene)
                if status == .success {
                    self.showMessage(
                        "Apple accepted the request for \(purchase.transactionID). The refund itself comes later."
                    )
                }
            } catch {
                self.showMessage("Transaction \(purchase.transactionID): \(error.localizedDescription)")
            }
        }
    }

    private func showMessage(_ message: String) {
        let alert = UIAlertController(title: "App Store Refund", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
        self.present(alert, animated: true)
    }
}
#endif
