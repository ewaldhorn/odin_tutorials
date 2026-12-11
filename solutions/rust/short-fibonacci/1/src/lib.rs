/// Create an empty vector
pub fn create_empty() -> Vec<u8> {
    vec![0;0]
}

/// Create a buffer of `count` zeroes.
///
/// Applications often use buffers when serializing data to send over the network.
pub fn create_buffer(count: usize) -> Vec<u8> {
    use std::convert::TryInto;
    vec![0; count.try_into().unwrap()]
}

/// Create a vector containing the first five elements of the Fibonacci sequence.
///
/// Fibonacci's sequence is the list of numbers where the next number is a sum of the previous two.
/// Its first five elements are `1, 1, 2, 3, 5`.
pub fn fibonacci() -> Vec<u8> {
    let mut v1 = vec![5u8; 5];
    
    for i in 0..4usize {
        if (i < 2) {
            v1[i] = 1u8;
        } else {
            v1[i] = v1[i-1] + v1[i-2];
        }
    }

    v1.to_vec()
}
