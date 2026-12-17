import Foundation

struct CourseInfoProgressViewModel {
    let progress: Float
    let progressLabelText: String
}

struct CourseInfoHeaderViewModel {
    let title: String
    let coverImageURL: URL?

    let rating: Int
    let learnersLabelText: String
    let progress: CourseInfoProgressViewModel?
    let isVerified: Bool
    let isEnrolled: Bool
    let isFavorite: Bool
    let isArchived: Bool
    let isWishlisted: Bool
    let isWishlistAvailable: Bool
    let isTryForFreeAvailable: Bool
    let isRevenueAvailable: Bool
    let isRestorePurchaseAvailable: Bool
    let purchaseFeedbackText: String?
    /// Placeholder shown instead of purchase details for showcase courses.
    let showcaseDescription: ShowcaseDescription?
    let buttonDescription: ButtonDescription

    struct ShowcaseDescription {
        let title: String
        let message: String
    }

    struct ButtonDescription {
        let title: String
        let subtitle: String?
        let isCallToAction: Bool
        let isEnabled: Bool
        let isPromo: Bool
        let isWishlist: Bool
    }
}
