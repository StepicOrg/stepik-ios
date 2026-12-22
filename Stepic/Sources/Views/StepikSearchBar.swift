import SnapKit
import UIKit

/// The search bar of the app. `NavigationSearchBarController` places it on a screen and handles its events.
final class StepikSearchBar: UISearchBar {
    enum Appearance {
        static let searchFieldPositionAdjustment = UIOffset(horizontal: -6, vertical: 0)

        // Height should be fixed and leq than 44pt (due to iOS 11+ strange nav bar)
        static let barHeight: CGFloat = 44.0
    }

    init(
        placeholder: String,
        textColor: UIColor = .stepikPrimaryText,
        autocapitalizationType: UITextAutocapitalizationType? = nil
    ) {
        super.init(frame: .zero)

        self.placeholder = placeholder
        self.searchBarStyle = .minimal
        if let autocapitalizationType = autocapitalizationType {
            self.autocapitalizationType = autocapitalizationType
        }

        self.searchTextField.backgroundColor = .clear
        self.searchTextField.textColor = textColor

        self.applySystemFixes()
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func applySystemFixes() {
        self.searchFieldBackgroundPositionAdjustment = Appearance.searchFieldPositionAdjustment
        self.translatesAutoresizingMaskIntoConstraints = false
        self.snp.makeConstraints { make in
            make.height.equalTo(Appearance.barHeight)
        }
    }
}

extension UISearchBar {
    var showsFilterButton: Bool {
        get {
            self.showsBookmarkButton
        }
        set {
            if newValue {
                self.setImage(
                    UIImage(named: "course-list-filter-slider")?.withRenderingMode(.alwaysTemplate),
                    for: .bookmark,
                    state: .normal
                )
            }
            self.showsBookmarkButton = newValue
        }
    }
}
