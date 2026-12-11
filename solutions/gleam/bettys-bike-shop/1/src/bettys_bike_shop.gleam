// TODO: import the `gleam/int` module
// TODO: import the `gleam/float` module
// TODO: import the `gleam/string` module
import gleam/int
import gleam/float
import gleam/string

pub fn pence_to_pounds(pence:Int)->Float {
  int.to_float(pence) /. 100.00
}

pub fn pounds_to_string(pounds:Float)->String {
  "£" <> float.to_string(pounds)
}
