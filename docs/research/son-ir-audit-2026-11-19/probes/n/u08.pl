my $o = bless { v => "a" }, "P"; sub P::f { $_[0]{v} = "z"; "b" } $o->{v} = $o->{v} . $o->f; print "$o->{v}\n";
