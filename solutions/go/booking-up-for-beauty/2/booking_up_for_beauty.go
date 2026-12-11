package booking

import "time"
import "fmt"

// Schedule returns a time.Time from a string containing a date.
func Schedule(date string) time.Time {
    t, _ := time.Parse("1/2/2006 15:04:05", date)
    return t
}

// HasPassed returns whether a date has passed.
func HasPassed(date string) bool {
	app, err := time.Parse("January 2, 2006 15:04:05", date)
    fmt.Println(err)
    fmt.Println(app)
    now := time.Now()
    return app.Before(now)
}

// IsAfternoonAppointment returns whether a time is in the afternoon.
func IsAfternoonAppointment(date string) bool {
	app, _ := time.Parse("Monday, January 2, 2006 15:04:05", date)
    return app.Hour() > 11 && app.Hour() < 18
}

// Description returns a formatted string of the appointment time.
func Description(date string) string {
    app := Schedule(date)
	return fmt.Sprintf("You have an appointment on %v, %v %d, %d, at %d:%d.", app.Weekday().String(), app.Month().String(), app.Day(), app.Year(), app.Hour(), app.Minute())
}

// AnniversaryDate returns a Time with this year's anniversary.
func AnniversaryDate() time.Time {
    t,_ := time.Parse("2006/01/02", "2024/09/15")
	return t
}
