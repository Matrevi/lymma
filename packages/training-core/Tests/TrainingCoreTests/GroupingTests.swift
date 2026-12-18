import Testing
import TrainingCore

@Test func onlyContinuousStillnessAfterARepCanSuggestReview() {
    var window = GroupingWindow()
    func update(_ sample: GroupingWindow.Sample, at time: Int64) -> Bool {
        window.update(sample, at: time)
    }
    #expect(!update(.still, at: 0))
    #expect(!update(.still, at: 5000))
    #expect(!update(.completedRep, at: 6000))
    #expect(!update(.still, at: 10490))
    #expect(update(.still, at: 10500))
    #expect(!update(.moving, at: 10501))
    #expect(!update(.still, at: 15500))
    #expect(!update(.signalLost, at: 17500))
    #expect(!update(.still, at: 20100))
    #expect(!update(.still, at: 20000))
    #expect(!update(.still, at: 24600))
    window.reset()
    #expect(!update(.still, at: 31000))
}
