import ComposableArchitecture
import Foundation
import Testing

@testable import Labelo

@MainActor
@Suite("Labels Tests")
struct LabelsTests {
    @Test
    func sortsSearchesAndPutsUrgentFirst() {
        let today = CalendarDay(year: 2027, month: 3, day: 1)
        let tea = Tag(name: "Tea", payload: .text("Mint"))
        let milk = Tag(name: "Milk", useBy: CalendarDay(year: 2027, month: 3, day: 2))
        let ham = Tag(name: "Ham", useBy: CalendarDay(year: 2027, month: 2, day: 2))
        let rice = Tag(name: "Rice", useBy: CalendarDay(year: 2028, month: 2, day: 2))
        var state = LabelsFeature.State(tags: [tea, milk, ham, rice])
        #expect(state.matches == [ham, milk, rice, tea])
        #expect(state.useSoon(today: today) == [ham, milk])
        state.search = "mint"
        #expect(state.matches == [tea])
    }

    @Test
    func removingALabelRemovesItsRecording() async {
        let tag = Tag(name: "Tea")
        let removed = LockIsolated<[String]>([])
        let store = TestStore(initialState: LabelDetailFeature.State(tag: tag)) { LabelDetailFeature() } withDependencies: {
            $0.database.delete = { tag in removed.withValue { $0.append(tag.name) } }
            $0.recording.delete = { _ in removed.withValue { $0.append("recording") } }
        }
        store.exhaustivity = .off
        await store.send(.deleteTapped)
        await store.send(.confirmDelete(.presented(.confirm)))
        await store.receive(\.delegate.deleted)
        #expect(removed.value == ["Tea", "recording"])
    }
}
