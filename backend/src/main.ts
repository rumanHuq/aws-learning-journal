import express from "express";

const app = express();

app.get("/", (_req, res) => {
  res.json({ hello: "world" });
});

const port = process.env["PORT"] || 3000;

app.listen(port, () => {
  console.log(`Server started on port: ${port}`);
});
