import XCTest

/// The Live Activity in a wild battle: compact island, expanded island, and the expanded island after FIGHT.
/// Run with `-only-testing:PokeWatchPhoneUITests/IslandShots`; the images are attachments in the result bundle.
@MainActor
final class IslandShots: XCTestCase {
    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testBattleInTheIsland() {
        let app = XCUIApplication()
        let awake = String(Date().timeIntervalSince1970 + 3 * 3600)
        app.launchArguments = ["-islandLiveActivity", "YES", "-islandBattleDemo", "YES", "-careWokeUntil", awake]
        app.launch()
        sleep(6)
        XCUIDevice.shared.press(.home)
        sleep(3)
        shot("island-compact")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03)).press(forDuration: 1.2)
        sleep(2)
        shot("island-expanded")
        let fight = springboard.buttons["FIGHT"]
        if fight.waitForExistence(timeout: 2) {
            fight.tap()
            sleep(2)
            shot("island-fight-1")
            sleep(2)
            shot("island-fight-2")
        }
    }
}
