sub f { $_[0] = "z" } my %h; f($h{k}); print exists $h{k} ? "e$h{k}" : "n", "\n";
