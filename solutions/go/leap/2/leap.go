package leap

// IsLeapYear will return a boolean value depending on whether the year is a leap year or not
func IsLeapYear(year int) bool {
    if year % 400 == 0 {
        return true
    } else {
    	return year % 4 == 0 && year % 100 != 0 
    }
}
