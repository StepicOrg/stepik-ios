import SnapKit
import UIKit

final class ExploreSearchBar: UISearchBar {
    enum Appearance {
        static let searchFieldPositionAdjustment = UIOffset(horizontal: -6, vertical: 0)
        static let textColor = UIColor.stepikPrimaryText

        // Height should be fixed and leq than 44pt (due to iOS 11+ strange nav bar)
        static let barHeight: CGFloat = 44.0

        static let placeholderText = NSLocalizedString("SearchCourses", comment: "")
    }

    weak var searchBarDelegate: UISearchBarDelegate?

    override weak var delegate: UISearchBarDelegate? {
        willSet {
            if newValue !== self {
                fatalError("Use property searchBarDelegate to set or get delegate")
            }
        }
    }

    private var searchField: UITextField? {
        self.value(forKey: "searchField") as? UITextField
    }

    override init(frame: CGRect) {
        super.init(frame: frame)

        self.delegate = self
        self.placeholder = Appearance.placeholderText
        self.searchBarStyle = .minimal

        self.searchField?.backgroundColor = .clear
        self.searchField?.textColor = Appearance.textColor

        self.applySystemFixes()
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func cancel() {
        self.resignFirstResponder()
        self.text?.removeAll()
        self.endEditing(true)
    }

    private func applySystemFixes() {
        self.searchFieldBackgroundPositionAdjustment = Appearance.searchFieldPositionAdjustment
        self.translatesAutoresizingMaskIntoConstraints = false
        self.snp.makeConstraints { make in
            make.height.equalTo(Appearance.barHeight)
        }
    }
}

/// Keeps the search bar level with the bar buttons.
///
/// Since iOS 26 a search bar set as the title view gets taller than the buttons, and its field sits below their center.
@available(iOS 26.0, *)
final class ExploreSearchBarContainerView: UIView {
    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.layoutFittingExpandedSize.width, height: ExploreSearchBar.Appearance.barHeight)
    }

    init(searchBar: ExploreSearchBar) {
        super.init(frame: .zero)

        self.addSubview(searchBar)
        searchBar.snp.makeConstraints { make in
            make.leading.trailing.centerY.equalToSuperview()
        }
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// Continues the navigation bar with a row for the search bar and the cancel button.
final class ExploreSearchRowView: UIView {
    enum Appearance {
        static let bottomInset: CGFloat = 8
        static let height = ExploreSearchBar.Appearance.barHeight + Self.bottomInset
    }

    init(navigationBar: UINavigationBar) {
        super.init(frame: .zero)

        self.backgroundColor = StyledNavigationController.Appearance.backgroundColor
        navigationBar.setBackgroundImage(UIImage(), for: .default)
        navigationBar.shadowImage = UIImage()
        navigationBar.tintColor = StyledNavigationController.Appearance.tintColor

        let separatorView = UIView()
        separatorView.backgroundColor = StyledNavigationController.Appearance.shadowViewColor

        self.addSubview(navigationBar)
        self.addSubview(separatorView)

        navigationBar.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview()
            make.height.equalTo(ExploreSearchBar.Appearance.barHeight)
        }
        separatorView.snp.makeConstraints { make in
            make.leading.trailing.bottom.equalToSuperview()
            make.height.equalTo(StyledNavigationController.Appearance.shadowViewHeight)
        }
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

extension ExploreSearchBar: UISearchBarDelegate {
    func searchBarTextDidBeginEditing(_ searchBar: UISearchBar) {
        self.searchBarDelegate?.searchBarTextDidBeginEditing?(searchBar)
    }

    func searchBarTextDidEndEditing(_ searchBar: UISearchBar) {
        self.searchBarDelegate?.searchBarTextDidEndEditing?(searchBar)
    }

    func searchBarCancelButtonClicked(_ searchBar: UISearchBar) {
        // On iPad the system also reports a tap on the clear button here, because the bar has no cancel button itself.
        guard searchBar.text?.isEmpty ?? true else {
            return
        }

        self.searchBarDelegate?.searchBarCancelButtonClicked?(searchBar)
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        self.searchBarDelegate?.searchBar?(searchBar, textDidChange: searchText)
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
        self.searchBarDelegate?.searchBarSearchButtonClicked?(searchBar)
    }

    func searchBarBookmarkButtonClicked(_ searchBar: UISearchBar) {
        self.searchBarDelegate?.searchBarBookmarkButtonClicked?(searchBar)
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
