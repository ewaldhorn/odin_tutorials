package grains

import "math"
import "errors"

func Square(number int) (uint64, error) {
    if number < 1 || number > 64 {
		return 0, errors.New("Values must between 1 and 64.")        
    }

    if number == 1 {
        return 1, nil
    }

	grains := uint64(math.Pow(2, float64(number-1)))
    
    return grains, nil
}

func Total() uint64 {
    var grandTotal uint64
    
	for i := 1; i <= 64; i++ {
        tmp,_ := Square(i)
        grandTotal += tmp
    }

    return grandTotal
}
