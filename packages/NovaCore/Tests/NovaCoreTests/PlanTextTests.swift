import XCTest
@testable import NovaCore

final class PlanTextTests:XCTestCase {
    func testDurations() {
        for (days,text) in [1:"1 день",3:"3 дня",11:"11 дней",14:"14 дней",21:"21 день",
                            30:"30 дней",90:"90 дней",112:"112 дней",180:"180 дней"] {
            XCTAssertEqual(PlanText.duration(days),text)
        }
    }

    func testOffer() throws {
        XCTAssertEqual(PlanText.confirmation(" ✌️ Свои ",switching:true,days:0),"✌️ Перейти на тариф «Свои»?")
        XCTAssertEqual(PlanText.confirmation("Стандарт",switching:false,days:30),"Купить тариф «Стандарт» на 30 дней?")
        let free = try Cabinet.decode(Cabinet.Quote.self,Data(#"{"upgrade_cost_kopeks":0,"can_switch":true}"#.utf8))
        XCTAssertEqual(free.price,0)
        XCTAssertNil(try Cabinet.decode(Cabinet.Quote.self,Data("{}".utf8)).price)
    }
}
