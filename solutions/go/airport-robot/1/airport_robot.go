package airportrobot

// Write your code here.
// This exercise does not have tests for each individual task.
// Try to solve all the tasks first before running the tests.
type Greeter interface {
    LanguageName() string
    Greet(name string) string
}

func SayHello(name string, greeter Greeter) string {
    return greeter.Greet(name)
}

type Italian struct {}
    
func (it Italian) LanguageName() string {
    return "Italian"
}

func (it Italian) Greet(name string) string {
    return "I can speak " + it.LanguageName() + ": Ciao " + name + "!"
}

type Portuguese struct {}
    
func (po Portuguese) LanguageName() string {
    return "Portuguese"
}
    
func (po Portuguese) Greet(name string) string {
    return "I can speak " + po.LanguageName() + ": Olá " + name + "!"
}
