import Testing
import CoreGraphics
@testable import Deskmates

@Suite struct PermissionSetupTests {
    @Test func keepAutomationDialogClear() throws {
        let size = CGSize(width: 360, height: 180)
        for x in [-1440, 0] {
            let area = CGRect(x: x, y: 25, width: 1024, height: 700)
            for dialog in [CGRect(x: x + 280, y: 250, width: 464, height: 240),
                           CGRect(x: x + 10, y: 32, width: 440, height: 280),
                           CGRect(x: x + 300, y: 30, width: 420, height: 260)] {
                let point = try #require(PermissionHighlight.position(for: dialog, size: size, in: area, prompting: true))
                let card = CGRect(origin: point, size: size)
                #expect(area.contains(card))
                #expect(!card.intersects(dialog))
            }
            #expect(PermissionHighlight.position(for: area, size: size, in: area, prompting: true) == nil)
        }
    }

    @Test func freshInstallAndUpdates() {
        #expect(PermissionSetup.initial(saved: nil, existingInstall: false) == .welcome)
        #expect(PermissionSetup.initial(saved: nil, existingInstall: true) == .finished)
        #expect(PermissionSetup.initial(saved: "finished", existingInstall: false) == .finished)
        #expect(PermissionSetup.initial(saved: "screen", existingInstall: true) == .automation)
    }

    @Test func recordingRestartComesLast() {
        let second = PermissionSetup.accessibility.next(access: true, capture: false)
        #expect(second == .automation)
        #expect(second.next(access: true, capture: true) == .summary)
        let third = second.next(access: true, capture: false)
        #expect(third == .screen)
        let resumed = PermissionSetup.initial(saved: third.rawValue, existingInstall: true)
        #expect(resumed == .screen)
        #expect(resumed.next(access: true, capture: true) == .summary)
    }

    @Test func skipAndResume() {
        #expect(PermissionSetup.welcome.next(access: false, capture: false) == .accessibility)
        #expect(PermissionSetup.welcome.next(access: true, capture: false) == .automation)
        #expect(PermissionSetup.welcome.next(access: true, capture: true) == .automation)
        #expect(PermissionSetup.accessibility.next(access: false, capture: false) == .automation)
        #expect(PermissionSetup.accessibility.next(access: true, capture: true) == .automation)
        #expect(PermissionSetup.screen.next(access: false, capture: false) == .summary)
        #expect(PermissionSetup.automation.next(access: false, capture: false) == .screen)
        #expect(PermissionSetup.summary.next(access: false, capture: false) == .finished)
    }

    @Test func dropAndRetryOnlyConfirmSystemAccess() {
        #expect(PermissionCheck.status(granted: false) == .instructions)
        #expect(PermissionCheck.status(granted: false, dropped: true) == .review)
        #expect(PermissionCheck.status(granted: false, resumed: true) == .review)
        #expect(PermissionCheck.status(granted: false, checked: true) == .pending)
        #expect(PermissionCheck.status(granted: true, checked: true) == .granted)
        #expect(PermissionCheck.status(granted: true, dropped: true) == .granted)
    }

    @Test func delayedGrantsDoNotBlockSetup() {
        var step = PermissionSetup.accessibility
        for expected in [PermissionSetup.automation, .screen, .summary, .finished] {
            step = step.next(access: false, capture: false)
            #expect(step == expected)
        }
        let reset = MaintenancePlan(mode: .reset, keepSettings: true)
        #expect(reset.preferences([PermissionSetup.attemptsKey: ["screenLast"]])[PermissionSetup.attemptsKey] == nil)
    }
}
