package scrabble

// A, E, I, O, U, L, N, R, S, T       1
// D, G                               2
// B, C, M, P                         3
// F, H, V, W, Y                      4
// K                                  5
// J, X                               8
// Q, Z                               10

import "strings"

func Score(word string) int {
	score := 0

	upperWord := strings.ToUpper(word)
    
	for _,ch := range("AEIOULNRST") {
        score += strings.Count(upperWord, string(ch)) 
    }

	for _,ch := range("DG") {
        score += strings.Count(upperWord, string(ch)) * 2
    }

	for _,ch := range("BCMP") {
        score += strings.Count(upperWord, string(ch)) * 3
    }    

	for _,ch := range("FHVWY") {
        score += strings.Count(upperWord, string(ch)) * 4
    }

	for _,ch := range("K") {
        score += strings.Count(upperWord, string(ch)) * 5
    }
    
	for _,ch := range("JX") {
        score += strings.Count(upperWord, string(ch)) * 8
    }
    
	for _,ch := range("QZ") {
        score += strings.Count(upperWord, string(ch)) * 10
    }
    
    return score
}
