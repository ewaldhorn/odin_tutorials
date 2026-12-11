const std = @import("std");

// As cumbersome and hard to read as I could make it.
pub fn hello() []const u8 {
    const str = "Hello, World!";
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
	const allocator = gpa.allocator();    

    var list = std.ArrayList(u8).initCapacity(allocator, str.len) catch |err| {
        if (err == std.mem.Allocator.Error.OutOfMemory) {
            return "";
        } else {
            return "";
        }
    };
    
    defer list.deinit();

    for (str) |c| {
        list.appendAssumeCapacity(c);
    }

    const result = list.toOwnedSlice() catch |err| {
        if (err == std.mem.Allocator.Error.OutOfMemory) {
            return "";
        } else {
            return "";
        }
    };
    return result;
}
