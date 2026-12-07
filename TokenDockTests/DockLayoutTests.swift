import XCTest
@testable import TokenDock

final class DockLayoutTests: XCTestCase {
    let visibleFrame = CGRect(x: 0, y: 80, width: 1440, height: 795)
    let screenFrame = CGRect(x: 0, y: 0, width: 1440, height: 875)

    func test_length() {
        let padding: CGFloat = 16 * 2
        let slots: CGFloat = 3 * 72
        let gaps: CGFloat = 2 * 8
        XCTAssertEqual(DockLayout.length(slotCount: 3), padding + slots + gaps)
        XCTAssertEqual(DockLayout.length(slotCount: 0), 200)
    }

    func test_right() {
        let length = DockLayout.length(slotCount: 3)
        let frame = DockLayout.frame(edge: .right, visibleFrame: visibleFrame, length: length, hidden: false)
        let expected = CGRect(
            x: 1440 - 68,
            y: 80 + (795 - length) / 2,
            width: 68,
            height: length
        )
        XCTAssertEqual(frame, expected)
    }

    func test_left() {
        let length = DockLayout.length(slotCount: 3)
        let frame = DockLayout.frame(edge: .left, visibleFrame: visibleFrame, length: length, hidden: false)
        let expected = CGRect(
            x: 0,
            y: 80 + (795 - length) / 2,
            width: 68,
            height: length
        )
        XCTAssertEqual(frame, expected)
    }

    func test_top() {
        let length = DockLayout.length(slotCount: 3)
        let frame = DockLayout.frame(edge: .top, visibleFrame: visibleFrame, length: length, hidden: false)
        let expected = CGRect(
            x: (1440 - length) / 2,
            y: 80 + 795 - 68,
            width: length,
            height: 68
        )
        XCTAssertEqual(frame, expected)
    }

    func test_bottom() {
        let length = DockLayout.length(slotCount: 3)
        let frame = DockLayout.frame(edge: .bottom, visibleFrame: visibleFrame, length: length, hidden: false)
        let expected = CGRect(
            x: (1440 - length) / 2,
            y: 80,
            width: length,
            height: 68
        )
        XCTAssertEqual(frame, expected)
    }

    func test_hidden_right_is_offscreen() {
        let length = DockLayout.length(slotCount: 3)
        let frame = DockLayout.frame(edge: .right, visibleFrame: visibleFrame, length: length, hidden: true)
        XCTAssertEqual(frame.minX, visibleFrame.maxX)
    }

    func test_hidden_left_is_offscreen() {
        let length = DockLayout.length(slotCount: 3)
        let frame = DockLayout.frame(edge: .left, visibleFrame: visibleFrame, length: length, hidden: true)
        XCTAssertEqual(frame.maxX, visibleFrame.minX)
    }

    func test_hidden_top_is_offscreen() {
        let length = DockLayout.length(slotCount: 3)
        let frame = DockLayout.frame(edge: .top, visibleFrame: visibleFrame, length: length, hidden: true)
        XCTAssertEqual(frame.minY, visibleFrame.maxY)
    }

    func test_hidden_bottom_is_offscreen() {
        let length = DockLayout.length(slotCount: 3)
        let frame = DockLayout.frame(edge: .bottom, visibleFrame: visibleFrame, length: length, hidden: true)
        XCTAssertEqual(frame.maxY, visibleFrame.minY)
    }

    func test_length_is_clamped_to_available_dimension() {
        let frame = DockLayout.frame(edge: .right, visibleFrame: visibleFrame, length: 2000, hidden: false)
        XCTAssertEqual(frame.height, visibleFrame.height)
    }

    func test_hot_zone_right() {
        let zone = DockLayout.hotZone(edge: .right, screenFrame: screenFrame)
        XCTAssertEqual(zone, CGRect(x: screenFrame.maxX - 4, y: screenFrame.minY, width: 4, height: screenFrame.height))
    }

    func test_hot_zone_left() {
        let zone = DockLayout.hotZone(edge: .left, screenFrame: screenFrame)
        XCTAssertEqual(zone, CGRect(x: screenFrame.minX, y: screenFrame.minY, width: 4, height: screenFrame.height))
    }

    func test_hot_zone_top() {
        let zone = DockLayout.hotZone(edge: .top, screenFrame: screenFrame)
        XCTAssertEqual(zone, CGRect(x: screenFrame.minX, y: screenFrame.maxY - 4, width: screenFrame.width, height: 4))
    }

    func test_hot_zone_bottom() {
        let zone = DockLayout.hotZone(edge: .bottom, screenFrame: screenFrame)
        XCTAssertEqual(zone, CGRect(x: screenFrame.minX, y: screenFrame.minY, width: screenFrame.width, height: 4))
    }

    func test_detail_right_is_left_of_bar() {
        let length = DockLayout.length(slotCount: 3)
        let barFrame = DockLayout.frame(edge: .right, visibleFrame: visibleFrame, length: length, hidden: false)
        let size = CGSize(width: 300, height: 92)
        let detail = DockLayout.detailFrame(edge: .right, barFrame: barFrame, slotIndex: 0, size: size)
        let slotCenterY = barFrame.maxY - 16 - 72 / 2
        XCTAssertEqual(detail.maxX, barFrame.minX - 8)
        XCTAssertEqual(detail.width, size.width)
        XCTAssertEqual(detail.height, size.height)
        XCTAssertEqual(detail.midY, slotCenterY)
    }

    func test_detail_left_is_right_of_bar() {
        let length = DockLayout.length(slotCount: 3)
        let barFrame = DockLayout.frame(edge: .left, visibleFrame: visibleFrame, length: length, hidden: false)
        let size = CGSize(width: 300, height: 92)
        let detail = DockLayout.detailFrame(edge: .left, barFrame: barFrame, slotIndex: 0, size: size)
        let slotCenterY = barFrame.maxY - 16 - 72 / 2
        XCTAssertEqual(detail.minX, barFrame.maxX + 8)
        XCTAssertEqual(detail.midY, slotCenterY)
    }

    func test_detail_top_is_below_bar() {
        let length = DockLayout.length(slotCount: 3)
        let barFrame = DockLayout.frame(edge: .top, visibleFrame: visibleFrame, length: length, hidden: false)
        let size = CGSize(width: 300, height: 92)
        let detail = DockLayout.detailFrame(edge: .top, barFrame: barFrame, slotIndex: 0, size: size)
        let slotCenterX = barFrame.minX + 16 + 72 / 2
        XCTAssertEqual(detail.maxY, barFrame.minY - 8)
        XCTAssertEqual(detail.midX, slotCenterX)
    }

    func test_detail_bottom_is_above_bar() {
        let length = DockLayout.length(slotCount: 3)
        let barFrame = DockLayout.frame(edge: .bottom, visibleFrame: visibleFrame, length: length, hidden: false)
        let size = CGSize(width: 300, height: 92)
        let detail = DockLayout.detailFrame(edge: .bottom, barFrame: barFrame, slotIndex: 0, size: size)
        let slotCenterX = barFrame.minX + 16 + 72 / 2
        XCTAssertEqual(detail.minY, barFrame.maxY + 8)
        XCTAssertEqual(detail.midX, slotCenterX)
    }

    func test_detail_right_slot_index_2_uses_per_slot_offset() {
        let barFrame = CGRect(x: 1372, y: 100, width: 68, height: 324)
        let size = CGSize(width: 200, height: 60)
        let detail = DockLayout.detailFrame(edge: .right, barFrame: barFrame, slotIndex: 2, size: size)
        XCTAssertEqual(detail, CGRect(x: 1164, y: 182, width: 200, height: 60))
    }

    func test_detail_bottom_slot_index_1_uses_per_slot_offset() {
        let barFrame = CGRect(x: 500, y: 80, width: 324, height: 68)
        let size = CGSize(width: 200, height: 60)
        let detail = DockLayout.detailFrame(edge: .bottom, barFrame: barFrame, slotIndex: 1, size: size)
        XCTAssertEqual(detail, CGRect(x: 532, y: 156, width: 200, height: 60))
    }

    // MARK: - Glass overhang (square corners on the screen-flush side)

    func test_glassOverhang_right() {
        let layout = DockLayout.glassOverhang(edge: .right, barSize: CGSize(width: 68, height: 300), overhang: 16)
        XCTAssertEqual(layout.glassFrame, CGRect(x: 0, y: 0, width: 84, height: 300))
        XCTAssertEqual(layout.contentFrame, CGRect(x: 0, y: 0, width: 68, height: 300))
    }

    func test_glassOverhang_left() {
        let layout = DockLayout.glassOverhang(edge: .left, barSize: CGSize(width: 68, height: 300), overhang: 16)
        XCTAssertEqual(layout.glassFrame, CGRect(x: -16, y: 0, width: 84, height: 300))
        XCTAssertEqual(layout.contentFrame, CGRect(x: 16, y: 0, width: 68, height: 300))
    }

    func test_glassOverhang_top() {
        let layout = DockLayout.glassOverhang(edge: .top, barSize: CGSize(width: 300, height: 68), overhang: 16)
        XCTAssertEqual(layout.glassFrame, CGRect(x: 0, y: 0, width: 300, height: 84))
        XCTAssertEqual(layout.contentFrame, CGRect(x: 0, y: 0, width: 300, height: 68))
    }

    func test_glassOverhang_bottom() {
        let layout = DockLayout.glassOverhang(edge: .bottom, barSize: CGSize(width: 300, height: 68), overhang: 16)
        XCTAssertEqual(layout.glassFrame, CGRect(x: 0, y: -16, width: 300, height: 84))
        XCTAssertEqual(layout.contentFrame, CGRect(x: 0, y: 16, width: 300, height: 68))
    }

    // MARK: - Size scaling (2026-12-07 addition)

    func test_length_at_small_scale() {
        let padding: CGFloat = 16 * 0.8
        let slotLength: CGFloat = 72 * 0.8
        let spacing: CGFloat = 8 * 0.8
        let expected: CGFloat = padding * 2 + 3 * slotLength + 2 * spacing
        XCTAssertEqual(DockLayout.length(slotCount: 3, scale: 0.8), expected)
        XCTAssertEqual(DockLayout.length(slotCount: 0, scale: 0.8), 200 * 0.8)
    }

    func test_length_at_large_scale() {
        let padding: CGFloat = 16 * 1.25
        let slotLength: CGFloat = 72 * 1.25
        let spacing: CGFloat = 8 * 1.25
        let expected: CGFloat = padding * 2 + 3 * slotLength + 2 * spacing
        XCTAssertEqual(DockLayout.length(slotCount: 3, scale: 1.25), expected)
        XCTAssertEqual(DockLayout.length(slotCount: 0, scale: 1.25), 200 * 1.25)
    }

    func test_frame_right_at_small_scale() {
        let length = DockLayout.length(slotCount: 3, scale: 0.8)
        let frame = DockLayout.frame(edge: .right, visibleFrame: visibleFrame, length: length, hidden: false, scale: 0.8)
        let expected = CGRect(
            x: 1440 - 68 * 0.8,
            y: 80 + (795 - length) / 2,
            width: 68 * 0.8,
            height: length
        )
        XCTAssertEqual(frame, expected)
    }

    func test_frame_right_at_large_scale() {
        let length = DockLayout.length(slotCount: 3, scale: 1.25)
        let frame = DockLayout.frame(edge: .right, visibleFrame: visibleFrame, length: length, hidden: false, scale: 1.25)
        let expected = CGRect(
            x: 1440 - 68 * 1.25,
            y: 80 + (795 - length) / 2,
            width: 68 * 1.25,
            height: length
        )
        XCTAssertEqual(frame, expected)
    }

    func test_frame_bottom_at_small_scale() {
        let length = DockLayout.length(slotCount: 3, scale: 0.8)
        let frame = DockLayout.frame(edge: .bottom, visibleFrame: visibleFrame, length: length, hidden: false, scale: 0.8)
        let expected = CGRect(
            x: (1440 - length) / 2,
            y: 80,
            width: length,
            height: 68 * 0.8
        )
        XCTAssertEqual(frame, expected)
    }

    func test_detail_right_at_small_scale() {
        let length = DockLayout.length(slotCount: 3, scale: 0.8)
        let barFrame = DockLayout.frame(edge: .right, visibleFrame: visibleFrame, length: length, hidden: false, scale: 0.8)
        let size = CGSize(width: 300, height: 92)
        let detail = DockLayout.detailFrame(edge: .right, barFrame: barFrame, slotIndex: 0, size: size, scale: 0.8)
        let slotCenterY = barFrame.maxY - 16 * 0.8 - 72 * 0.8 / 2
        XCTAssertEqual(detail.maxX, barFrame.minX - 8 * 0.8)
        XCTAssertEqual(detail.width, size.width)
        XCTAssertEqual(detail.height, size.height)
        XCTAssertEqual(detail.midY, slotCenterY)
    }

    func test_detail_right_at_large_scale() {
        let length = DockLayout.length(slotCount: 3, scale: 1.25)
        let barFrame = DockLayout.frame(edge: .right, visibleFrame: visibleFrame, length: length, hidden: false, scale: 1.25)
        let size = CGSize(width: 300, height: 92)
        let detail = DockLayout.detailFrame(edge: .right, barFrame: barFrame, slotIndex: 0, size: size, scale: 1.25)
        let slotCenterY = barFrame.maxY - 16 * 1.25 - 72 * 1.25 / 2
        XCTAssertEqual(detail.maxX, barFrame.minX - 8 * 1.25)
        XCTAssertEqual(detail.width, size.width)
        XCTAssertEqual(detail.height, size.height)
        XCTAssertEqual(detail.midY, slotCenterY)
    }

    func test_detail_right_slot_index_2_uses_per_slot_offset_at_scale() {
        let barFrame = CGRect(x: 1372, y: 100, width: 68, height: 324)
        let size = CGSize(width: 200, height: 60)
        let scale: CGFloat = 1.25
        let detail = DockLayout.detailFrame(edge: .right, barFrame: barFrame, slotIndex: 2, size: size, scale: scale)
        let offset = CGFloat(2) * (72 * scale + 8 * scale)
        let expected = CGRect(
            x: barFrame.minX - 8 * scale - size.width,
            y: barFrame.maxY - 16 * scale - 72 * scale / 2 - offset - size.height / 2,
            width: size.width,
            height: size.height
        )
        XCTAssertEqual(detail, expected)
    }

    func test_metrics_defaults_match_base_constants() {
        let metrics = DockMetrics.default
        XCTAssertEqual(metrics.thickness, DockLayout.thickness)
        XCTAssertEqual(metrics.slotLength, DockLayout.slotLength)
        XCTAssertEqual(metrics.spacing, DockLayout.spacing)
        XCTAssertEqual(metrics.padding, DockLayout.padding)
        XCTAssertEqual(metrics.emptyLength, DockLayout.emptyLength)
        XCTAssertEqual(metrics.glassOverhang, 16)
        XCTAssertEqual(metrics.detailCornerRadius, 14)
    }

    func test_metrics_scales_small_and_large() {
        let small = DockMetrics(scale: 0.8)
        XCTAssertEqual(small.thickness, 68 * 0.8)
        XCTAssertEqual(small.glassOverhang, 16 * 0.8)
        XCTAssertEqual(small.detailCornerRadius, 14 * 0.8)

        let large = DockMetrics(scale: 1.25)
        XCTAssertEqual(large.thickness, 68 * 1.25)
        XCTAssertEqual(large.glassOverhang, 16 * 1.25)
        XCTAssertEqual(large.detailCornerRadius, 14 * 1.25)
    }

    // MARK: - Continuous scale range (2026-12-07 slider addition): 0.6 / 1.6

    func test_length_at_min_scale() {
        let padding: CGFloat = 16 * 0.6
        let slotLength: CGFloat = 72 * 0.6
        let spacing: CGFloat = 8 * 0.6
        let expected: CGFloat = padding * 2 + 3 * slotLength + 2 * spacing
        XCTAssertEqual(DockLayout.length(slotCount: 3, scale: 0.6), expected)
    }

    func test_length_at_max_scale() {
        let padding: CGFloat = 16 * 1.6
        let slotLength: CGFloat = 72 * 1.6
        let spacing: CGFloat = 8 * 1.6
        let expected: CGFloat = padding * 2 + 3 * slotLength + 2 * spacing
        XCTAssertEqual(DockLayout.length(slotCount: 3, scale: 1.6), expected)
    }

    func test_frame_right_at_min_scale() {
        let length = DockLayout.length(slotCount: 3, scale: 0.6)
        let frame = DockLayout.frame(edge: .right, visibleFrame: visibleFrame, length: length, hidden: false, scale: 0.6)
        let expected = CGRect(
            x: 1440 - 68 * 0.6,
            y: 80 + (795 - length) / 2,
            width: 68 * 0.6,
            height: length
        )
        XCTAssertEqual(frame, expected)
    }

    func test_frame_right_at_max_scale() {
        let length = DockLayout.length(slotCount: 3, scale: 1.6)
        let frame = DockLayout.frame(edge: .right, visibleFrame: visibleFrame, length: length, hidden: false, scale: 1.6)
        let expected = CGRect(
            x: 1440 - 68 * 1.6,
            y: 80 + (795 - length) / 2,
            width: 68 * 1.6,
            height: length
        )
        XCTAssertEqual(frame, expected)
    }

    // MARK: - Offset (drag-to-move, 2026-12-07 addition)

    func test_frame_right_offset_half_matches_centered_default() {
        let length = DockLayout.length(slotCount: 3)
        let defaulted = DockLayout.frame(edge: .right, visibleFrame: visibleFrame, length: length, hidden: false)
        let explicit = DockLayout.frame(edge: .right, visibleFrame: visibleFrame, length: length, hidden: false, offset: 0.5)
        XCTAssertEqual(defaulted, explicit)
    }

    func test_frame_right_offset_zero_is_at_top() {
        let length = DockLayout.length(slotCount: 3)
        let frame = DockLayout.frame(edge: .right, visibleFrame: visibleFrame, length: length, hidden: false, offset: 0)
        // offset 0 = visual top: the bar's top edge sits at the frame's top.
        XCTAssertEqual(frame.maxY, visibleFrame.maxY)
    }

    func test_frame_right_offset_one_is_at_bottom() {
        let length = DockLayout.length(slotCount: 3)
        let frame = DockLayout.frame(edge: .right, visibleFrame: visibleFrame, length: length, hidden: false, offset: 1)
        XCTAssertEqual(frame.minY, visibleFrame.minY)
    }

    func test_frame_bottom_offset_zero_is_at_left() {
        let length = DockLayout.length(slotCount: 3)
        let frame = DockLayout.frame(edge: .bottom, visibleFrame: visibleFrame, length: length, hidden: false, offset: 0)
        XCTAssertEqual(frame.minX, visibleFrame.minX)
    }

    func test_frame_bottom_offset_one_is_at_right() {
        let length = DockLayout.length(slotCount: 3)
        let frame = DockLayout.frame(edge: .bottom, visibleFrame: visibleFrame, length: length, hidden: false, offset: 1)
        XCTAssertEqual(frame.maxX, visibleFrame.maxX)
    }

    func test_frame_offset_beyond_0_1_still_clamps_onscreen() {
        // `frame` itself clamps to 0...1 isn't required (callers clamp
        // before storing), but a caller that somehow passes an
        // out-of-range offset must still get a frame fully on screen.
        let length = DockLayout.length(slotCount: 3)
        let overTop = DockLayout.frame(edge: .right, visibleFrame: visibleFrame, length: length, hidden: false, offset: -0.5)
        XCTAssertLessThanOrEqual(overTop.maxY, visibleFrame.maxY)
        XCTAssertGreaterThanOrEqual(overTop.minY, visibleFrame.minY)

        let overBottom = DockLayout.frame(edge: .right, visibleFrame: visibleFrame, length: length, hidden: false, offset: 1.5)
        XCTAssertLessThanOrEqual(overBottom.maxY, visibleFrame.maxY)
        XCTAssertGreaterThanOrEqual(overBottom.minY, visibleFrame.minY)
    }

    func test_offsetFraction_right_matches_frame_centers() {
        let visibleFrame = self.visibleFrame
        XCTAssertEqual(DockLayout.offsetFraction(edge: .right, location: CGPoint(x: 0, y: visibleFrame.maxY), visibleFrame: visibleFrame), 0)
        XCTAssertEqual(DockLayout.offsetFraction(edge: .right, location: CGPoint(x: 0, y: visibleFrame.minY), visibleFrame: visibleFrame), 1)
        XCTAssertEqual(DockLayout.offsetFraction(edge: .right, location: CGPoint(x: 0, y: visibleFrame.midY), visibleFrame: visibleFrame), 0.5)
    }

    func test_offsetFraction_bottom_matches_frame_centers() {
        let visibleFrame = self.visibleFrame
        XCTAssertEqual(DockLayout.offsetFraction(edge: .bottom, location: CGPoint(x: visibleFrame.minX, y: 0), visibleFrame: visibleFrame), 0)
        XCTAssertEqual(DockLayout.offsetFraction(edge: .bottom, location: CGPoint(x: visibleFrame.maxX, y: 0), visibleFrame: visibleFrame), 1)
        XCTAssertEqual(DockLayout.offsetFraction(edge: .bottom, location: CGPoint(x: visibleFrame.midX, y: 0), visibleFrame: visibleFrame), 0.5)
    }

    func test_offsetFraction_clamps_outside_visibleFrame() {
        let visibleFrame = self.visibleFrame
        XCTAssertEqual(DockLayout.offsetFraction(edge: .right, location: CGPoint(x: 0, y: visibleFrame.maxY + 500), visibleFrame: visibleFrame), 0)
        XCTAssertEqual(DockLayout.offsetFraction(edge: .right, location: CGPoint(x: 0, y: visibleFrame.minY - 500), visibleFrame: visibleFrame), 1)
    }

    // MARK: - Edge snapping on drag release (2026-12-07 addition)

    func test_snapEdge_stays_on_current_when_far_from_other_edges() {
        let newEdge = DockLayout.snapEdge(current: .right, location: CGPoint(x: 700, y: 400), screenFrame: screenFrame)
        XCTAssertEqual(newEdge, .right)
    }

    func test_snapEdge_switches_when_within_threshold_and_closer() {
        // Dragging a right-docked bar to within 80pt of the top edge, far
        // from the right edge, should snap to top.
        let location = CGPoint(x: 700, y: screenFrame.maxY - 10)
        let newEdge = DockLayout.snapEdge(current: .right, location: location, screenFrame: screenFrame)
        XCTAssertEqual(newEdge, .top)
    }

    func test_snapEdge_does_not_switch_when_other_edge_is_further_than_threshold() {
        let location = CGPoint(x: 700, y: screenFrame.maxY - 81)
        let newEdge = DockLayout.snapEdge(current: .right, location: location, screenFrame: screenFrame)
        XCTAssertEqual(newEdge, .right)
    }

    func test_snapEdge_prefers_current_edge_when_it_is_still_closer() {
        // Near the right-bottom corner: right edge is closer than bottom,
        // and the bar is already on right, so it should stay there.
        let location = CGPoint(x: screenFrame.maxX - 10, y: screenFrame.minY + 50)
        let newEdge = DockLayout.snapEdge(current: .right, location: location, screenFrame: screenFrame)
        XCTAssertEqual(newEdge, .right)
    }

    func test_snapEdge_picks_closest_other_edge_among_multiple_candidates() {
        // Near the bottom-left corner, starting on top: both left and
        // bottom are within threshold, bottom is closer.
        let location = CGPoint(x: screenFrame.minX + 30, y: screenFrame.minY + 10)
        let newEdge = DockLayout.snapEdge(current: .top, location: location, screenFrame: screenFrame)
        XCTAssertEqual(newEdge, .bottom)
    }

    /// The content must sit exactly on the visible (window-bounds) part of
    /// the glass, i.e. the glass frame translated by the content origin
    /// gives back the bar's own bounds.
    func test_glassOverhang_contentCoversVisibleBar() {
        let size = CGSize(width: 68, height: 300)
        for edge in DockEdge.allCases {
            let barSize = (edge == .left || edge == .right) ? size : CGSize(width: size.height, height: size.width)
            let layout = DockLayout.glassOverhang(edge: edge, barSize: barSize, overhang: 16)
            let visibleInBar = layout.contentFrame.offsetBy(dx: layout.glassFrame.minX, dy: layout.glassFrame.minY)
            XCTAssertEqual(visibleInBar, CGRect(origin: .zero, size: barSize), "\(edge)")
        }
    }
}
