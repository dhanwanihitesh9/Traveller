import XCTest

/// Drives the real app through the flows used in the Instagram Reels while the
/// simulator screen is being recorded. Each step prints a "PROMO-MARK" line with
/// a wall-clock time, so the recording can be cut at the right moments.
final class PromoRecording: XCTestCase {
    let app = XCUIApplication()

    func mark(_ label: String) {
        print(String(format: "PROMO-MARK %.3f %@", Date().timeIntervalSince1970, label))
    }

    func wait(_ s: Double) { Thread.sleep(forTimeInterval: s) }

    func tapButton(_ label: String, timeout: Double = 15) {
        let b = app.buttons[label].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: timeout), "No button \(label)")
        b.tap()
    }

    func tapArrive() {
        let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Arrive in'")).firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 20))
        mark("arrive-tap")
        b.tap()
    }

    func testRecordPromo() {
        continueAfterFailure = true
        app.launch()
        mark("launch")
        wait(12)                       // globe spins while the weather loads
        mark("globe-idle")
        wait(6)

        // Radio roulette: Surprise me, arrive, hear the city, next city, next city.
        for round in 0..<3 {
            mark("surprise-\(round)")
            tapButton("Surprise me")
            wait(4)
            tapArrive()
            wait(9)
            mark("arrived-\(round)")
            wait(3)
            tapButton("Back to the globe")
            wait(2.5)
        }

        // Boarding-pass story: search Lisbon, fly there, arrive, scroll the city.
        mark("search-lisbon")
        tapButton("Search stations")
        wait(1)
        let field = app.searchFields.firstMatch
        if field.waitForExistence(timeout: 10) { field.tap(); field.typeText("Lisbon") }
        wait(2)
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Lisbon'")).firstMatch
        if row.waitForExistence(timeout: 10) { row.tap() }
        mark("fly-lisbon")
        wait(4.5)
        tapArrive()
        wait(10)
        mark("lisbon-scroll")
        for i in 0..<9 {
            app.swipeUp(velocity: .slow)
            mark("lisbon-scroll-\(i)")
            wait(2.5)
        }
        mark("lisbon-next-city")
        app.swipeDown(velocity: .fast); app.swipeDown(velocity: .fast); app.swipeDown(velocity: .fast)
        wait(2)
        tapButton("Next city")
        wait(8)
        tapButton("Back to the globe")
        wait(2.5)

        // Filters: after dark, around midnight, raining now.
        for f in ["After dark", "Around midnight", "Raining now"] {
            mark("filter-\(f)")
            tapButton(f)
            wait(5)
        }
        mark("rain-surprise")
        tapButton("Surprise me")
        wait(4)
        tapArrive()
        wait(10)
        mark("rain-arrived")
        wait(4)
        tapButton("Back to the globe")
        wait(2)
        tapButton("All cities")
        wait(4)
        mark("end")
    }
}
