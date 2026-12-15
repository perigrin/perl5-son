our $x = ""; sub f { $x .= defined wantarray ? "D" : "V"; 1 } f(); print "$x\n";
