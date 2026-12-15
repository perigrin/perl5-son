my @a = (1, 2); sub f { my $r = \@_; $r->[0] = 9 } f(@a); print "@a\n";
