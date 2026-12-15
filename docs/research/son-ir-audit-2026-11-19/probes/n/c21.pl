our $x = "ab"; sub f { $x = "xyz"; 1 } my $l = length($x) + f(); print "$l\n";
