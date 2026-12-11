package logs

import "strings"

// Application identifies the application emitting the given log.
func Application(log string) string {
    for _,v := range []rune(log) {
        if v == '❗' {
            return "recommendation"
        }
        if v == '🔍' {
            return "search"
        }
        if v == '☀' {
            return "weather"
        }
    }
    
    return "default"
}

// Replace replaces all occurrences of old with new, returning the modified log
// to the caller.
func Replace(log string, oldRune, newRune rune) (ns string) {
	ns = strings.Replace(log, string(oldRune), string(newRune), -1)
    return
}

// WithinLimit determines whether or not the number of characters in log is
// within the limit.
func WithinLimit(log string, limit int) bool {
	return len([]rune(log)) <= limit
}
