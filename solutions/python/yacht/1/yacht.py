# Score categories.
# Change the values as you see fit.
YACHT = 'yacht'
ONES = 'one'
TWOS = 'two'
THREES = 'three'
FOURS = 'four'
FIVES = 'five'
SIXES = 'six'
FULL_HOUSE = 'full'
FOUR_OF_A_KIND = 'kind'
LITTLE_STRAIGHT = 'little'
BIG_STRAIGHT = 'big'
CHOICE = 'any'

def count(dice, target):
    total = 0
    for i in range(0,5):
        if dice[i] == target:
            total = total + 1
    return total

def score(dice, category):
    dice.sort()
    
    if category == YACHT:
        if dice[0] == dice[1] and dice[1] == dice[4]:
            return 50
        else:
            return 0
    if category == ONES:
        return count(dice, 1)
    if category == TWOS:
        return count(dice, 2) * 2
    if category == THREES:
        return count(dice, 3) * 3
    if category == FOURS:
        return count(dice, 4) * 4
    if category == FIVES:
        return count(dice, 5) * 5
    if category == SIXES:
        return count(dice, 6) * 6
    if category == FULL_HOUSE:
        t1 = count(dice, dice[0])
        t2 = count(dice, dice[4])

        if t1 == 2 and t2 == 3 or t1 == 3 and t2 == 2:
            return (t1 * dice[0]) + (t2 * dice[4])
        else:
            return 0
    if category == FOUR_OF_A_KIND:
        t1 = count(dice, dice[0])
        t2 = count(dice, dice[4])

        if t1 >= 4:
            return 4 * dice[0]

        if t2 >= 4:
            return 4 * dice[4]
        
        return 0
    if category == LITTLE_STRAIGHT:
        if dice == [1,2,3,4,5]:
            return 30
        else:
            return 0
    if category == BIG_STRAIGHT:
        if dice == [2,3,4,5,6]:
            return 30
        else:
            return 0
    if category == CHOICE:
        return dice[0] + dice[1] + dice[2] + dice[3] + dice[4]
        
