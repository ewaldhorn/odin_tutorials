package gross

// Units stores the Gross Store unit measurements.
func Units() map[string]int {
	units := map[string]int{}
    units["quarter_of_a_dozen"] = 3
    units["half_of_a_dozen"] = 6
    units["dozen"] = 12
    units["small_gross"] = 120
    units["gross"] = 144
    units["great_gross"] = 1728

    return units
}

// NewBill creates a new bill.
func NewBill() map[string]int {
	return make(map[string]int)
}

// AddItem adds an item to customer bill.
func AddItem(bill, units map[string]int, item, unit string) bool {
    val,found := units[unit]

    if !found {
        return false
    }

    billItem, billItemFound := bill[item]

    if billItemFound {
        bill[item] = billItem + val
    } else {
    	bill[item] = val
    }

    return true
}

// RemoveItem removes an item from customer bill.
func RemoveItem(bill, units map[string]int, item, unit string) bool {
	billItem, found := bill[item]

    if !found {
        return false
    }

    unitItem, unitFound := units[unit]

    if !unitFound {
        return false
    }

    if billItem < unitItem {
        return false
    }

    if billItem == unitItem {
        delete(bill, item)
        return true
    }

    bill[item] = billItem - unitItem
    return true
}

// GetItem returns the quantity of an item that the customer has in his/her bill.
func GetItem(bill map[string]int, item string) (int, bool) {
	count, found := bill[item]
    return count, found
}
