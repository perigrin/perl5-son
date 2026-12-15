sub mk { my $n = shift; sub { $n++ } } my $k = mk(5); $k->(); print $k->(), "\n";
