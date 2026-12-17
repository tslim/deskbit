import Testing
@testable import Deskbit

@Test func miniTooBatteryReadsOnlyThePresentSpeaker() {
    let report = """
    Now drawing from 'AC Power'
     -InternalBattery-0 (id=11)    100%; charged present: true
     -Divoom MiniToo-Audio (id=-2143022190)\t90%; discharging present: true
     -Keyboard (id=15)    45%; charging present: true
    """
    #expect(MiniTooBattery.parse(report) == MiniTooBattery(percent: 90, charging: false))
    #expect(MiniTooBattery.parse("-Divoom MiniToo-App (id=12) 20%; charging present: true") ==
            MiniTooBattery(percent: 20, charging: true))
    #expect(MiniTooBattery.parse("-Divoom MiniToo-Audio (id=12) 100%; charged present: true") ==
            MiniTooBattery(percent: 100, charging: false))
}

@Test func miniTooBatteryFallsBackWhenMacOSDropsThePowerSource() {
    let report = "-Keyboard (id=15) 45%; charging present: true"
    #expect(MiniTooBattery.parse(report, bluetooth: { [90] }) ==
            MiniTooBattery(percent: 90, charging: false))
    for levels: [Int?] in [[], [nil], [0], [-1], [101], [90, 70], [90, nil]] {
        #expect(MiniTooBattery.parse(report, bluetooth: { levels }) == nil)
    }
}

@Test func miniTooBatteryPrefersPowerSourceAndPreservesAmbiguity() {
    let report = "-Divoom MiniToo-Audio (id=1) 25%; charging present: true"
    #expect(MiniTooBattery.parse(report, bluetooth: { [90] }) ==
            MiniTooBattery(percent: 25, charging: true))
    #expect(MiniTooBattery.parse(report + "\n" + report, bluetooth: { [90] }) == nil)
}

@Test func miniTooBatteryHidesUnavailableOrAmbiguousReadings() {
    let speaker = "-Divoom MiniToo-Audio (id=1) 50%; discharging present: true"
    for report in ["", "-Other MiniToo-Audio (id=1) 90%; charging present: true",
                   "-Divoom MiniToo-Audio (id=1) 80%; discharging present: false",
                   "-Divoom MiniToo-Audio (id=1) 101%; charging present: true",
                   "-Divoom MiniToo-Audio (id=1) -1%; charging present: true",
                   "-Divoom MiniToo-Audio (id=1) 75%; discharging",
                   speaker + "\n-Divoom MiniToo-Audio (id=2) 60%; charging present: true"] {
        #expect(MiniTooBattery.parse(report) == nil)
    }
}
