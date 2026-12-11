package isogram

import "strings"

func IsIsogram(word string) (result bool) {
	result = true

	tmpWord := strings.ToLower(word)
    
	for _,ch := range tmpWord {
        if ch != ' ' && ch != '-' {
        	if strings.Count(tmpWord, string(ch)) > 1 {
            	result = false
            	break
        	}
        }
    }
    
    return 
}
