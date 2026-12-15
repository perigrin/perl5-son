our $g = 1; sub r { $g } sub t { local $g = 2; r() } print t(), $g, "\n";
