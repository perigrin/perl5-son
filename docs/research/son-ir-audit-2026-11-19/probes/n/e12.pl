my $x = "a"; eval { $x = "b"; die { v => $x } }; print "$x $@->{v}\n";
