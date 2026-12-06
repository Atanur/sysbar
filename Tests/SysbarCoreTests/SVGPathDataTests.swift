import CoreGraphics
import Foundation
import Testing
@testable import SysbarCore

@Suite struct SVGPathDataTests {
    @Test func linesAndAClosedShapeAreRead() throws {
        let path = try #require(SVGPathData.cgPath("M2 3L12 3 12 9H2V3Z"))
        #expect(path.boundingBoxOfPath == CGRect(x: 2, y: 3, width: 10, height: 6))
    }

    @Test func curvesAndQuadraticsAreRead() throws {
        let cubic = try #require(SVGPathData.cgPath("M0 0C0 10 10 10 10 0Z"))
        #expect(cubic.boundingBox.width == 10)
        let quad = try #require(SVGPathData.cgPath("M0 0Q5 10 10 0Z"))
        #expect(quad.boundingBox.width == 10)
    }

    @Test func numbersMayRunTogetherTheWaySvgWritesThem() throws {
        // "-1.5.5" is -1.5 and .5; "1e1" is ten.
        let path = try #require(SVGPathData.cgPath("M0 0L-1.5.5L1e1 2Z"))
        #expect(path.boundingBoxOfPath == CGRect(x: -1.5, y: 0, width: 11.5, height: 2))
    }

    @Test func aMoveCanBeFollowedByMorePointsWhichAreLines() throws {
        let path = try #require(SVGPathData.cgPath("M0 0 4 0 4 4Z"))
        #expect(path.boundingBoxOfPath == CGRect(x: 0, y: 0, width: 4, height: 4))
    }

    @Test func badDataGivesNothing() {
        #expect(SVGPathData.cgPath("") == nil)
        #expect(SVGPathData.cgPath("L1 1") == nil)
        #expect(SVGPathData.cgPath("M0 0L1") == nil)
        #expect(SVGPathData.cgPath("M0 0X1 1") == nil)
    }

    @Test func everyBundledMarkIsAShapeInsideItsBox() throws {
        for mark in AgentMark.allCases {
            let path = try #require(SVGPathData.cgPath(mark.pathData), "\(mark) does not parse")
            let box = path.boundingBoxOfPath
            #expect(box.width > 8 && box.height > 8, "\(mark) is too small: \(box)")
            #expect(box.minX >= -0.01 && box.minY >= -0.01 && box.maxX <= 24.01 && box.maxY <= 24.01, "\(mark) leaves its box: \(box)")
        }
    }

    @Test func everyAgentHasAMark() {
        for agent in AgentID.allCases { #expect(agent.mark.pathData.count > 20) }
    }
}
