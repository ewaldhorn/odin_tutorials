package parsinglogfiles

import "regexp"
import "fmt"

func IsValidLine(text string) bool {
    re, err := regexp.Compile(`^(\[(TRC|DBG|WRN|FTL|ERR|INF)\])`)
    if err != nil {
        fmt.Println("Error compiling regex for IsValidLine:", err)
        return false
    }

	return re.MatchString(text)
}

func SplitLogLine(text string) []string {
	re, err := regexp.Compile(`<[~\*=\-]*>`)
    if err != nil {
        fmt.Println("Error compiling regex for SplitLogLine:", err)
        return make([]string, 0)
    }

	return re.Split(text, -1)
}

func CountQuotedPasswords(lines []string) int {
	re, err := regexp.Compile(`".*(?i)password.*"`)
    if err != nil {
        fmt.Println("Error compiling regex for CountQuotedPasswords:", err)
        return 0
    }

	total := 0
	for _, line := range lines {
		if re.MatchString(line) {
			total += 1
		}
	}
	return total

}

func RemoveEndOfLineText(text string) string {
	re := regexp.MustCompile(`end-of-line\d*`)
	return re.ReplaceAllString(text, "")
}

func TagWithUserName(lines []string) []string {
	re := regexp.MustCompile(`User\s+(\w*)`)
	result := make([]string, len(lines))
	copy(result, lines)
	for i, line := range result {
		if submatches := re.FindStringSubmatch(line); submatches != nil {
			result[i] = fmt.Sprintf("[USR] %s %s", submatches[1], line)
		}
	}
	return result
}
