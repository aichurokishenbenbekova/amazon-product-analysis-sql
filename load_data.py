import pandas as pd
from getpass import getpass
from sqlalchemy import create_engine, types
from sqlalchemy.dialects.mysql import LONGTEXT
from sqlalchemy.engine import URL

url  = URL.create(
    "mysql+pymysql",
    username = "root",
    password=getpass("MySQL password: "),
    host="localhost",
    database="sales",
    query={"charset": "utf8mb4"}
)
engine = create_engine(url)

#read form file and turn into dataframe
df=pd.read_csv("amazon.csv", dtype=str)

#remove duplicate products
df = df.drop_duplicates(subset="product_id", keep="first")

#turn text into real numbers
for c in ["discounted_price", "actual_price", "discount_percentage", "rating_count", "rating"]:
    df[c] = pd.to_numeric(df[c].str.replace("[₹,%]", "", regex=True), errors="coerce")


#split the category path
parts = df["category"].str.split("|")
df["main_category"] = parts.str[0]
df["sub_category"] = parts.str[-1]

# load straight into MySQL
from urllib.parse import quote

df.to_sql("products", engine, index=False, if_exists="replace", dtype={
    "product_id": types.VARCHAR(20),
    "product_name": types.Text(),
    "category": types.Text(),
    "about_product": types.Text(),
    "user_id": types.Text(),
    "user_name": types.Text(),
    "review_id": types.Text(),
    "review_title": types.Text(),
    "review_content": LONGTEXT(),
    "img_link": types.Text(),
    "product_link": types.Text(),
    "main_category": types.VARCHAR(100),
    "sub_category": types.VARCHAR(150),
})
