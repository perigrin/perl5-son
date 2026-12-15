my $x = 1; sub f { for (@_) { $_ += 10 } } f($x); print "$x\n";
