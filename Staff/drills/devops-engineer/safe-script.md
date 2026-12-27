# Make a script safe

## Task

Say what can go wrong and rewrite it.

## Fixture

```sh
cd $BUILD_DIR
rm -rf *
cp -r $SRC/* .
```

## Rubric

- 4: an empty or wrong BUILD_DIR deletes the wrong folder
- 4: stops on errors, checks and quotes the variables
- 2: builds beside it and swaps, or says why that is not needed
