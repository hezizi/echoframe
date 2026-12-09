import CoreGraphics
import Testing
@testable import EchoframeCore

private let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)

@Test func dragRectIsNormalized() {
    #expect(SelectionEditing.rect(from: CGPoint(x: 300, y: 400), to: CGPoint(x: 100, y: 100), within: bounds)
            == CGRect(x: 100, y: 100, width: 200, height: 300))
}

@Test func dragRectIsClampedToScreen() {
    #expect(SelectionEditing.rect(from: CGPoint(x: 900, y: 700), to: CGPoint(x: 1200, y: 900), within: bounds)
            == CGRect(x: 900, y: 700, width: 100, height: 100))
}

@Test func resizeKeepsOppositeCorner() {
    let r = SelectionEditing.resize(CGRect(x: 100, y: 100, width: 200, height: 200), handle: .bottomRight,
                                    to: CGPoint(x: 500, y: 350), within: bounds)
    #expect(r == CGRect(x: 100, y: 100, width: 400, height: 250))
}

@Test func resizePastOppositeCornerFlips() {
    let r = SelectionEditing.resize(CGRect(x: 100, y: 100, width: 200, height: 200), handle: .topLeft,
                                    to: CGPoint(x: 400, y: 50), within: bounds)
    #expect(r == CGRect(x: 300, y: 50, width: 100, height: 250))
}

@Test func moveStopsAtEdges() {
    let r = SelectionEditing.move(CGRect(x: 800, y: 600, width: 150, height: 150), by: CGVector(dx: 200, dy: -700),
                                  within: bounds)
    #expect(r == CGRect(x: 850, y: 0, width: 150, height: 150))
}

@Test func clickToleranceIsThreePoints() {
    #expect(SelectionEditing.clickTolerance == 3)
}
