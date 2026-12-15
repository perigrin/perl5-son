our $g = 1; my $v = do { local $g = 2; sub { $g } }; print $v->(), "\n";
