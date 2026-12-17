@testable
import Stepic

import Nimble
import Quick
import SwiftyJSON

class CourseSpec: QuickSpec {
    override func spec() {
        describe("Course") {
            describe("JSON parsing") {
                it("parses with default_promo_code fields") {
                    // Given
                    let json = TestData.courseWithDefaultPromoCode

                    // When
                    let course = Course(json: json)

                    // Then
                    expect(course.id) == 191
                    expect(course.defaultPromoCodeName) == "SALE100"
                    expect(course.defaultPromoCodePrice) == 2790.0
                    expect(course.defaultPromoCodeDiscount) == 100.0
                    expect(course.defaultPromoCodeExpireDate).toNot(beNil())
                }

                it("parses without default_promo_code fields") {
                    // Given
                    let json = TestData.courseWithoutDefaultPromoCode

                    // When
                    let course = Course(json: json)

                    // Then
                    expect(course.id) == 191
                    expect(course.defaultPromoCodeName).to(beNil())
                    expect(course.defaultPromoCodePrice).to(beNil())
                    expect(course.defaultPromoCodeDiscount).to(beNil())
                    expect(course.defaultPromoCodeExpireDate).to(beNil())
                }

                for (name, value) in [
                    ("plain", JSON("plain")),
                    ("unknown", JSON("future_kind")),
                    ("null", JSON.null),
                    ("number", JSON(42))
                ] {
                    it("keeps \(name) product_kind on the ordinary course path") {
                        var json = TestData.courseWithDefaultPromoCode
                        json["product_kind"] = value
                        let course = Course(json: json)
                        expect(course.productKind) == .plain
                        expect(course.isShowcase) == false
                    }
                }

                it("keeps missing product_kind on the ordinary course path") {
                    let course = Course(json: TestData.courseWithDefaultPromoCode)
                    expect(course.productKind) == .plain
                    expect(course.isShowcase) == false
                }

                it("clears showcase when a later response omits product_kind") {
                    var json = TestData.courseWithDefaultPromoCode
                    json["product_kind"] = "showcase"
                    let course = Course(json: json)
                    course.update(json: TestData.courseWithDefaultPromoCode)
                    expect(course.isShowcase) == false
                }

                it("handles cached courses without a product kind") {
                    let course = Course(json: TestData.courseWithDefaultPromoCode)
                    course.managedProductKind = nil
                    expect(course.productKind) == .plain
                    expect(course.isShowcase) == false
                }

                it("parses showcase product_kind") {
                    // Given
                    var json = TestData.courseWithDefaultPromoCode
                    json["product_kind"] = "showcase"

                    // When
                    let course = Course(json: json)

                    // Then
                    expect(course.productKind) == .showcase
                    expect(course.isShowcase) == true
                }
            }
        }
    }
}
