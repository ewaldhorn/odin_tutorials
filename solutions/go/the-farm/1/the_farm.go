package thefarm

import (
	"errors"
    "fmt"
)

var SillyNephewError = errors.New("silly nephew, there cannot be -10 cows")

// DivideFood computes the fodder amount per cow for the given cows.
func DivideFood(weightFodder WeightFodder, cows int) (float64, error) {
	weight, err := weightFodder.FodderAmount()

	if err != nil && err != ErrScaleMalfunction {
        return 0, err
    }

    if weight < 0 {
        return 0, errors.New("negative fodder")
    }
    
	if cows == 0 {
        return 0, errors.New("division by zero")
    }

    if cows < 0 {
        return 0, errors.New(fmt.Sprintf("silly nephew, there cannot be %d cows", cows))
    }
    
	if err == ErrScaleMalfunction {
        if weight > 0 {
        	return (weight * 2.0) / float64(cows), nil
        } else if weight < 0 {
        	err = errors.New("negative fodder")
        }
    } else {
    	if weight < 0 {
            weight = 0.0
            err = errors.New("negative fodder")
        } else {
        	weight = weight / float64(cows)
            return weight, nil
        }
    }
    
    return 0, err
}
