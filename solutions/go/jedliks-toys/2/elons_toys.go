package elon

import "fmt"

func (car *Car) Drive() {    
    if car.battery >= car.batteryDrain {
        car.battery -= car.batteryDrain
        car.distance += car.speed
    }
}

func (car Car) DisplayDistance() (str string) {
    str = fmt.Sprintf("Driven %d meters", car.distance)
    return
} 

func (car Car) DisplayBattery() string {
    return fmt.Sprintf("Battery at %d%%", car.battery)
} 

func (car Car) CanFinish(trackDistance int) bool {
    batteryNeeded := float32(trackDistance) / float32(car.speed) * float32(car.batteryDrain)
    return batteryNeeded <= float32(car.battery)
}
