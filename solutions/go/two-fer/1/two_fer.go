// Package twofer contains my solution to the Two-fer problem.
package twofer

import "fmt"

// ShareWith is called by the tests to ensure it generates the correct output
func ShareWith(name string) string {
    if len(name) == 0 {
        name = "you"
    }
    return fmt.Sprintf("One for %v, one for me.", name)
}
