our $g = 1; my $s = \$g; sub f { $g = 5 } f(); print $$s, "\n";
