our $g = 1; my $f = sub { $g * 10 }; $g = 2; my @r = map { $f->() + $_ } 1 .. 2; print "@r\n";
