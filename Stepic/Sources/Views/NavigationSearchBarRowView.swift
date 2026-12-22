import SnapKit
import UIKit

/// Continues the navigation bar with a row for the search bar and the cancel button.
final class NavigationSearchBarRowView: UIView {
    enum Appearance {
        static let bottomInset: CGFloat = 8
        static let height = StepikSearchBar.Appearance.barHeight + Self.bottomInset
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
            make.height.equalTo(StepikSearchBar.Appearance.barHeight)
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

/// Keeps the search bar level with the bar buttons.
///
/// Since iOS 26 a search bar set as the title view gets taller than the buttons, and its field sits below their center.
@available(iOS 26.0, *)
final class NavigationSearchBarContainerView: UIView {
    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.layoutFittingExpandedSize.width, height: StepikSearchBar.Appearance.barHeight)
    }

    init(searchBar: UISearchBar) {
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
