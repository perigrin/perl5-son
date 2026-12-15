sub f { $_[0] = 5 } our $g = 1; my $r = \$g; f($$r); print "$g\n";
