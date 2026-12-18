import CoreGraphics
import Testing
@testable import LunarApp

@Suite("Switch Interaction Tests")
struct SwitchInteractionTests {
    @Test("Geometry anchors knob inward at both ends for standard and compact sizes", arguments: [false, true])
    func geometryAnchorsInward(compact: Bool) {
        let metrics = LunarSwitchMetrics(compact: compact)

        for knobWidth in [metrics.knobDiameter, metrics.activeKnobWidth] {
            let startX = metrics.knobOffsetX(progress: 0, knobWidth: knobWidth)
            #expect(startX == metrics.inset)

            let endX = metrics.knobOffsetX(progress: 1, knobWidth: knobWidth)
            #expect(abs((endX + knobWidth) - (metrics.trackWidth - metrics.inset)) < 0.0001)

            // Out-of-bounds progress clamps cleanly to track bounds.
            #expect(metrics.knobOffsetX(progress: -0.5, knobWidth: knobWidth) == startX)
            #expect(metrics.knobOffsetX(progress: 1.5, knobWidth: knobWidth) == endX)
        }
    }

    @Test("Dragging past midpoint commits state transition")
    func dragPastMidpointCommits() {
        let metrics = LunarSwitchMetrics(compact: false)
        let halfTravel = metrics.activeTravel * 0.55

        let offToOnProgress = LunarSwitchDragMath.progress(startIsOn: false, translationX: halfTravel, metrics: metrics)
        let offHasDragged = LunarSwitchDragMath.didCrossDragThreshold(translationX: halfTravel, previouslyDragged: false)
        #expect(offHasDragged)
        #expect(offToOnProgress >= 0.5)
        #expect(
            LunarSwitchDragMath.resolveEndState(
                startIsOn: false,
                hasDragged: offHasDragged,
                progress: offToOnProgress,
                endLocation: CGPoint(x: 20, y: 10),
                metrics: metrics
            ) == true
        )

        let onToOffProgress = LunarSwitchDragMath.progress(startIsOn: true, translationX: -halfTravel, metrics: metrics)
        let onHasDragged = LunarSwitchDragMath.didCrossDragThreshold(translationX: -halfTravel, previouslyDragged: false)
        #expect(onHasDragged)
        #expect(onToOffProgress < 0.5)
        #expect(
            LunarSwitchDragMath.resolveEndState(
                startIsOn: true,
                hasDragged: onHasDragged,
                progress: onToOffProgress,
                endLocation: CGPoint(x: 10, y: 10),
                metrics: metrics
            ) == false
        )
    }

    @Test("Mid-drag release before midpoint cancels toggle")
    func midDragBeforeMidpointCancels() {
        let metrics = LunarSwitchMetrics(compact: false)
        let partialDrag = metrics.activeTravel * 0.35

        let progress = LunarSwitchDragMath.progress(startIsOn: false, translationX: partialDrag, metrics: metrics)
        let hasDragged = LunarSwitchDragMath.didCrossDragThreshold(translationX: partialDrag, previouslyDragged: false)
        #expect(hasDragged)
        #expect(progress > 0 && progress < 0.5)

        let resolvedOff = LunarSwitchDragMath.resolveEndState(
            startIsOn: false,
            hasDragged: hasDragged,
            progress: progress,
            endLocation: CGPoint(x: 14, y: 10),
            metrics: metrics
        )
        #expect(resolvedOff == false)

        let onPartialProgress = LunarSwitchDragMath.progress(startIsOn: true, translationX: -partialDrag, metrics: metrics)
        let resolvedOn = LunarSwitchDragMath.resolveEndState(
            startIsOn: true,
            hasDragged: true,
            progress: onPartialProgress,
            endLocation: CGPoint(x: 22, y: 10),
            metrics: metrics
        )
        #expect(resolvedOn == true)
    }

    @Test("Dragging past midpoint then pulling back cancels without click toggle")
    func crossThenPullBackCancels() {
        let metrics = LunarSwitchMetrics(compact: false)

        // First move past midpoint (~80%) so drag latches `hasDragged == true`.
        let forwardDrag = metrics.activeTravel * 0.8
        let latchedDrag = LunarSwitchDragMath.didCrossDragThreshold(translationX: forwardDrag, previouslyDragged: false)
        #expect(latchedDrag)
        let midProgress = LunarSwitchDragMath.progress(startIsOn: false, translationX: forwardDrag, metrics: metrics)
        #expect(midProgress >= 0.5)

        // Then pull back to the origin (`dx = 0`) and release inside the track.
        let stillDragged = LunarSwitchDragMath.didCrossDragThreshold(translationX: 0, previouslyDragged: latchedDrag)
        let pulledBackProgress = LunarSwitchDragMath.progress(startIsOn: false, translationX: 0, metrics: metrics)
        #expect(stillDragged)
        #expect(pulledBackProgress == 0)

        let resolved = LunarSwitchDragMath.resolveEndState(
            startIsOn: false,
            hasDragged: stillDragged,
            progress: pulledBackProgress,
            endLocation: CGPoint(x: 8, y: 10),
            metrics: metrics
        )
        #expect(resolved == false)
    }

    @Test("Click toggles inside hit bounds and cancels when dragged vertically off")
    func clickAndVerticalCancel() {
        let metrics = LunarSwitchMetrics(compact: false)

        // Small jitter below drag threshold inside track acts as click.
        let jitter = LunarSwitchDragMath.dragThreshold - 0.5
        let didDrag = LunarSwitchDragMath.didCrossDragThreshold(translationX: jitter, previouslyDragged: false)
        #expect(!didDrag)

        let clickToggled = LunarSwitchDragMath.resolveEndState(
            startIsOn: false,
            hasDragged: didDrag,
            progress: 0.1,
            endLocation: CGPoint(x: metrics.trackWidth * 0.5, y: metrics.trackHeight * 0.5),
            metrics: metrics
        )
        #expect(clickToggled == true)

        // Press and drag vertically far away without horizontal drag cancels.
        let draggedOff = LunarSwitchDragMath.resolveEndState(
            startIsOn: false,
            hasDragged: false,
            progress: 0,
            endLocation: CGPoint(x: metrics.trackWidth * 0.5, y: metrics.trackHeight + 24),
            metrics: metrics
        )
        #expect(draggedOff == false)
    }
}
