package purchase
import "fmt"

// NeedsLicense determines whether a license is needed to drive a type of vehicle. Only "car" and "truck" require a license.
func NeedsLicense(kind string) (check bool) {
	check = kind == "car" || kind == "truck"
    return
}

// ChooseVehicle recommends a vehicle for selection. It always recommends the vehicle that comes first in lexicographical order.
func ChooseVehicle(option1, option2 string) string {
    fmt.Println("Selecting between ", option1, " and ", option2, option1 < option2)
	if option1 < option2 {
        return option1 + " is clearly the better choice."
    } else {
    	return option2 + " is clearly the better choice."
    }
}

// CalculateResellPrice calculates how much a vehicle can resell for at a certain age.
func CalculateResellPrice(originalPrice, age float64) float64 {
    resell := 0.0
	if age < 3.0 {
        resell = originalPrice * 0.8
    } else if age >= 10.0 {
    	resell = originalPrice * 0.5
    } else {
    	resell = originalPrice * 0.7
    }

    fmt.Println("Resell:", resell)
    return resell
}
