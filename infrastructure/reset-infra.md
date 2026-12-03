Below one-liner will reset environment in docker ministack, after that terraform will remove it's state and then apply a new one.

```sh
curl -X POST http://localhost:4566/_ministack/reset && \
terraform distroy --auto-approve && \
terraform approve--auto-approve
```
