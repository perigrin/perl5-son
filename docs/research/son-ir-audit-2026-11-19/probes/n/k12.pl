my $x = 1; sub outer { my $f = sub { $x = 2 }; $f->(); $x } print outer(), "\n";
