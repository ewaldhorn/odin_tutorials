// Package weather does weather things.
package weather

// CurrentCondition Stores current weather conditions.
var CurrentCondition string

// CurrentLocation Stores current location.
var CurrentLocation string

/*
Forecast thingie.
*/
func Forecast(city, condition string) (output string) {
	CurrentLocation, CurrentCondition = city, condition
	output = CurrentLocation + " - current weather condition: " + CurrentCondition
    return
}
