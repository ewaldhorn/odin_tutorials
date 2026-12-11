package lasagna

// TODO: define the 'PreparationTime()' function
func PreparationTime(layers []string, prepTime int) int {
    total := 0

    if prepTime == 0 {
        total = len(layers) * 2
    } else {
    	total = len(layers) * prepTime
    }

    return total
}

// TODO: define the 'Quantities()' function
func Quantities(layers []string) (int, float64) {
    noodles := 0
    sauce := 0.0

    for i := 0; i < len(layers); i++ {
        if layers[i] == "noodles" {
            noodles += 50
        } else if layers[i] == "sauce" {
        	sauce += 0.2
        }
    }

    return noodles, sauce
}

// TODO: define the 'AddSecretIngredient()' function
func AddSecretIngredient(secrets, layers []string) {
  //   for i := 0; i < len(secrets); i++ {
  //       found := false

		// for j := 0; j < len(layers); j++ {
  //           if layers[j] == secrets[i] {
  //               found = true
  //               break
  //           }
  //       }
        
  //       if !found {
  //           layers = append(layers, secrets[i])
  //       }
  //   }

  //   fmt.Println("We have ", layers)
    layers[len(layers)-1] = secrets[len(secrets)-1]
}

// TODO: define the 'ScaleRecipe()' function
func ScaleRecipe(portions []float64, quantities int) []float64 {
    var scaledQuantities []float64

    for i := 0; i < len(portions); i++ {
        scaledQuantities = append(scaledQuantities, (portions[i]/2.0) * float64(quantities))
    }

    return scaledQuantities
}
